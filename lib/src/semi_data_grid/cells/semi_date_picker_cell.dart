import 'package:flutter/widgets.dart';

import '../../components/semi_date_picker.dart';
import '../../components/semi_time_picker.dart';
import '../internal/data_grid/render/semi_draw_text.dart';
import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `DateKind` (`date-picker-cell.tsx:38`).
enum SemiDatePickerFormat { date, time, datetimeLocal }

/// `DatePickerCellProps` (`date-picker-cell.tsx:20-36`).
@immutable
class SemiDatePickerCellData {
  const SemiDatePickerCellData({
    required this.date,
    required this.displayDate,
    required this.format,
    this.timezoneOffset,
    this.min,
    this.max,
    this.step,
  });

  final DateTime? date;
  final String displayDate;
  final SemiDatePickerFormat format;
  final int? timezoneOffset;
  final Object? min;
  final Object? max;
  final String? step;

  SemiDatePickerCellData copyWith({DateTime? date, bool clearDate = false}) =>
      SemiDatePickerCellData(
        date: clearDate ? null : date ?? this.date,
        displayDate: displayDate,
        format: format,
        timezoneOffset: timezoneOffset,
        min: min,
        max: max,
        step: step,
      );
}

/// `DatePickerCell` (`date-picker-cell.tsx:74`).
class SemiDatePickerCell extends SemiCustomCell<SemiDatePickerCellData> {
  const SemiDatePickerCell({
    required SemiDatePickerCellData data,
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
  SemiDatePickerCell withSpan(SemiSpan span) => SemiDatePickerCell(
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

DateTime? _parseIso(SemiDatePickerFormat format, String text) {
  if (text.isEmpty) return null;
  if (format == SemiDatePickerFormat.time) {
    return DateTime.tryParse('1970-01-01T$text') ??
        DateTime.tryParse('1970-01-01T${text}Z');
  }
  return DateTime.tryParse(text);
}

/// `DatePickerCell` renderer (`date-picker-cell.tsx:145-183`).
class SemiDatePickerCellRenderer
    extends SemiCustomRenderer<SemiDatePickerCellData> {
  const SemiDatePickerCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiDatePickerCellData;

  @override
  SemiDatePickerCellData? onPasteData(
    String toPaste,
    SemiDatePickerCellData data,
  ) {
    if (toPaste.isEmpty) return data.copyWith(clearDate: true);
    final timestamp = int.tryParse(toPaste);
    final parsed = timestamp != null
        ? DateTime.fromMillisecondsSinceEpoch(timestamp)
        : _parseIso(data.format, toPaste);
    return data.copyWith(date: parsed, clearDate: parsed == null);
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiDatePickerCellData>;
    drawTextCell(args, cell.data.displayDate, contentAlign: cell.contentAlign);
  }

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) {
    final data = (cell as SemiCustomCell<SemiDatePickerCellData>).data;
    return metrics.width(data.displayDate, theme.baseTextStyle) +
        theme.cellHorizontalPadding * 2;
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) => _SemiDatePickerEditor(props: props));
  }
}

class _SemiDatePickerEditor extends StatelessWidget {
  const _SemiDatePickerEditor({required this.props});

  final SemiEditorProps props;

  @override
  Widget build(BuildContext context) {
    final cell = props.value as SemiCustomCell<SemiDatePickerCellData>;
    final data = cell.data;
    if (cell.readonly) return Text(data.displayDate);

    void commit(DateTime? date) {
      props.onChange(
        cell.copyWith(
          data: data.copyWith(date: date, clearDate: date == null),
        ),
      );
    }

    if (data.format == SemiDatePickerFormat.time) {
      return SemiTimePicker(
        value: data.date,
        onChanged: (date, _) => commit(date as DateTime?),
      );
    }
    return SemiDatePicker(
      type: data.format == SemiDatePickerFormat.date
          ? SemiDatePickerType.date
          : SemiDatePickerType.dateTime,
      value: data.date,
      onChanged: (date, _) => commit(date as DateTime?),
    );
  }
}
