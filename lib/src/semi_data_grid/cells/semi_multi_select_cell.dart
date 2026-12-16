import 'package:flutter/widgets.dart';

import '../../components/semi_button.dart';
import '../../components/semi_checkbox.dart';
import '../../components/semi_input.dart';
import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `SelectOption` (`multi-select-cell.tsx:13`).
@immutable
class SemiMultiSelectOption {
  const SemiMultiSelectOption({required this.value, this.label, this.color});

  final String value;
  final String? label;
  final Color? color;
}

/// `MultiSelectCellProps` (`multi-select-cell.tsx:15-30`).
@immutable
class SemiMultiSelectCellData {
  const SemiMultiSelectCellData({
    required this.values,
    this.options,
    this.allowCreation = false,
    this.allowDuplicates = false,
  });

  final List<String>? values;
  final List<Object?>? options;
  final bool allowCreation;
  final bool allowDuplicates;

  SemiMultiSelectCellData copyWith({
    List<String>? values,
    bool clearValues = false,
  }) => SemiMultiSelectCellData(
    values: clearValues ? null : values ?? this.values,
    options: options,
    allowCreation: allowCreation,
    allowDuplicates: allowDuplicates,
  );
}

class _ResolvedOption {
  const _ResolvedOption(this.value, this.label, this.color);

  final String value;
  final String label;
  final Color? color;
}

List<_ResolvedOption> _prepareOptions(List<Object?>? options) => [
  for (final option in options ?? const <Object?>[])
    if (option is SemiMultiSelectOption)
      _ResolvedOption(option.value, option.label ?? option.value, option.color)
    else if (option is String)
      _ResolvedOption(option, option, null)
    else if (option == null)
      const _ResolvedOption('', '', null),
];

/// `MultiSelectCell` (`multi-select-cell.tsx:223`).
class SemiMultiSelectCell extends SemiCustomCell<SemiMultiSelectCellData> {
  const SemiMultiSelectCell({
    required SemiMultiSelectCellData data,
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
  SemiMultiSelectCell withSpan(SemiSpan span) => SemiMultiSelectCell(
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

/// `MultiSelectCell` renderer (`multi-select-cell.tsx:467-566`).
class SemiMultiSelectCellRenderer
    extends SemiCustomRenderer<SemiMultiSelectCellData> {
  const SemiMultiSelectCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiMultiSelectCellData;

  @override
  SemiMultiSelectCellData? onPasteData(
    String toPaste,
    SemiMultiSelectCellData data,
  ) {
    if (toPaste.trim().isEmpty) return data.copyWith(values: const []);

    var values = toPaste.split(',').map((s) => s.trim()).toList();
    if (!data.allowDuplicates) {
      final seen = <String>{};
      values = [
        for (final value in values)
          if (seen.add(value)) value,
      ];
    }
    if (!data.allowCreation) {
      final options = _prepareOptions(data.options);
      values = [
        for (final value in values)
          if (options.any((option) => option.value == value)) value,
      ];
    }
    if (values.isEmpty) return null;
    return data.copyWith(values: values);
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiMultiSelectCellData>;
    final data = cell.data;
    final values = data.values;
    if (values == null) return;
    final theme = args.theme;
    final rect = args.rect;
    final metrics = args.metrics ?? SemiTextMetrics();
    final options = _prepareOptions(data.options);
    final drawArea = SemiRectangle(
      x: rect.x + theme.cellHorizontalPadding,
      y: rect.y + theme.cellVerticalPadding,
      width: rect.width - 2 * theme.cellHorizontalPadding,
      height: rect.height - 2 * theme.cellVerticalPadding,
    );
    final rows = (drawArea.height / (theme.bubbleHeight + theme.bubblePadding))
        .floor()
        .clamp(1, 1000);
    var x = drawArea.x;
    var row = 1;
    var y = rows == 1
        ? drawArea.y + (drawArea.height - theme.bubbleHeight) / 2
        : drawArea.y +
              (drawArea.height -
                      rows * theme.bubbleHeight -
                      (rows - 1) * theme.bubblePadding) /
                  2;
    for (final value in values) {
      _ResolvedOption? matched;
      for (final option in options) {
        if (option.value == value) {
          matched = option;
          break;
        }
      }
      final color =
          matched?.color ??
          (args.highlighted ? theme.bgBubbleSelected : theme.bgBubble);
      final displayText = matched?.label ?? value;
      final width =
          metrics.width(displayText, theme.baseTextStyle) +
          theme.bubblePadding * 2;
      if (x != drawArea.x &&
          x + width > drawArea.x + drawArea.width &&
          row < rows) {
        row++;
        y += theme.bubbleHeight + theme.bubblePadding;
        x = drawArea.x;
      }
      args.canvas.drawPath(
        roundedRectPath(
          SemiRectangle(x: x, y: y, width: width, height: theme.bubbleHeight),
          theme.roundingRadius ?? theme.bubbleHeight / 2,
        ),
        Paint()..color = color,
      );
      final textColor = matched?.color != null
          ? (color.computeLuminance() > 0.5
                ? const Color(0xFF000000)
                : const Color(0xFFFFFFFF))
          : theme.textBubble;
      final painter = metrics.painter(
        displayText,
        theme.baseTextStyle.copyWith(color: textColor),
      );
      painter.paint(
        args.canvas,
        Offset(
          x + theme.bubblePadding,
          y + theme.bubbleHeight / 2 - painter.height / 2,
        ),
      );
      x += width + theme.bubbleMargin;
      if (x > drawArea.x + drawArea.width + theme.cellHorizontalPadding &&
          row >= rows) {
        break;
      }
    }
  }

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) {
    final data = (cell as SemiCustomCell<SemiMultiSelectCellData>).data;
    final values = data.values;
    if (values == null || values.isEmpty) {
      return theme.cellHorizontalPadding * 2;
    }
    final options = _prepareOptions(data.options);
    var bubblesWidth = 0.0;
    for (final value in values) {
      String? label;
      for (final option in options) {
        if (option.value == value) {
          label = option.label;
          break;
        }
      }
      bubblesWidth +=
          metrics.width(label ?? value, theme.baseTextStyle) +
          theme.bubblePadding * 2 +
          theme.bubbleMargin;
    }
    return bubblesWidth + 2 * theme.cellHorizontalPadding - theme.bubbleMargin;
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor(
      (props) => _SemiMultiSelectEditor(props: props),
      disablePadding: true,
    );
  }
}

class _SemiMultiSelectEditor extends StatefulWidget {
  const _SemiMultiSelectEditor({required this.props});

  final SemiEditorProps props;

  @override
  State<_SemiMultiSelectEditor> createState() => _SemiMultiSelectEditorState();
}

class _SemiMultiSelectEditorState extends State<_SemiMultiSelectEditor> {
  late final SemiCustomCell<SemiMultiSelectCellData> _cell;
  late List<String> _values;
  final TextEditingController _newValue = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cell = widget.props.value as SemiCustomCell<SemiMultiSelectCellData>;
    _values = List.of(_cell.data.values ?? const []);
  }

  @override
  void dispose() {
    _newValue.dispose();
    super.dispose();
  }

  void _emit() {
    widget.props.onChange(
      _cell.copyWith(data: _cell.data.copyWith(values: List.of(_values))),
    );
  }

  void _toggle(String value) {
    if (_values.contains(value)) {
      _values.remove(value);
    } else {
      if (!_cell.data.allowDuplicates && _values.contains(value)) return;
      _values.add(value);
    }
    setState(() {});
    _emit();
  }

  void _addCustom() {
    final value = _newValue.text.trim();
    if (value.isEmpty) return;
    if (!_cell.data.allowDuplicates && _values.contains(value)) return;
    _values.add(value);
    _newValue.clear();
    setState(() {});
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final data = _cell.data;
    if (_cell.readonly) {
      return Text(_values.join(', '));
    }
    final options = _prepareOptions(data.options);
    return SizedBox(
      width: 280,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final option in options)
              GestureDetector(
                onTap: () => _toggle(option.value),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _values.contains(option.value),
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
                        color: option.color ?? themeBgBubble(context),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(option.label),
                    ),
                  ],
                ),
              ),
            if (data.allowCreation)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newValue,
                      decoration: const InputDecoration(
                        hintText: 'Add...',
                        isDense: true,
                      ),
                    ),
                  ),
                  TextButton(onPressed: _addCustom, child: const Text('Add')),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Color themeBgBubble(BuildContext context) {
    // The editor runs inside the Material app shell; using a neutral fallback
    // keeps this lightweight list readable without importing the Semi theme.
    return Theme.of(context).colorScheme.surfaceContainerHighest;
  }
}
