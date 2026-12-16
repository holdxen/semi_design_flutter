import 'package:flutter/material.dart';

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

String _isoFor(
  SemiDatePickerFormat format,
  DateTime? date,
  int? offsetMinutes,
) {
  if (date == null) return '';
  final adjusted = offsetMinutes == null
      ? date
      : date.add(Duration(minutes: offsetMinutes));
  final iso = adjusted.toIso8601String();
  return switch (format) {
    SemiDatePickerFormat.date => iso.split('T').first,
    SemiDatePickerFormat.time => iso.split('T').last.replaceAll('Z', ''),
    SemiDatePickerFormat.datetimeLocal => iso.replaceAll('Z', ''),
  };
}

DateTime? _parseIso(SemiDatePickerFormat format, String text) {
  if (text.isEmpty) return null;
  if (format == SemiDatePickerFormat.time) {
    return DateTime.tryParse('1970-01-01T$text') ??
        DateTime.tryParse('1970-01-01T${text}Z');
  }
  return DateTime.tryParse(text);
}

DateTime? _coerceDate(Object? value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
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

class _SemiDatePickerEditor extends StatefulWidget {
  const _SemiDatePickerEditor({required this.props});

  final SemiEditorProps props;

  @override
  State<_SemiDatePickerEditor> createState() => _SemiDatePickerEditorState();
}

class _SemiDatePickerEditorState extends State<_SemiDatePickerEditor> {
  late final SemiCustomCell<SemiDatePickerCellData> _cell;
  late final SemiDatePickerCellData _data;
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _cell = widget.props.value as SemiCustomCell<SemiDatePickerCellData>;
    _data = _cell.data;
    _controller = TextEditingController(
      text: _isoFor(_data.format, _data.date, _data.timezoneOffset),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _commit(DateTime? date) {
    widget.props.onChange(
      _cell.copyWith(
        data: _data.copyWith(date: date, clearDate: date == null),
      ),
    );
  }

  Future<void> _pick() async {
    final initial = _data.date ?? DateTime.now();
    final min = _coerceDate(_data.min);
    final max = _coerceDate(_data.max);
    if (_data.format == SemiDatePickerFormat.time) {
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(initial),
      );
      if (picked == null) return;
      final date = DateTime(1970, 1, 1, picked.hour, picked.minute);
      _controller.text = _isoFor(_data.format, date, _data.timezoneOffset);
      _commit(date);
      return;
    }
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: min ?? DateTime(2000),
      lastDate: max ?? DateTime(2100),
    );
    if (pickedDate == null) return;
    if (_data.format == SemiDatePickerFormat.datetimeLocal) {
      final pickedTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(initial),
      );
      if (pickedTime == null) return;
      final date = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
      _controller.text = _isoFor(_data.format, date, _data.timezoneOffset);
      _commit(date);
      return;
    }
    _controller.text = _isoFor(_data.format, pickedDate, _data.timezoneOffset);
    _commit(pickedDate);
  }

  @override
  Widget build(BuildContext context) {
    if (_cell.readonly) {
      return Text(_data.displayDate);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 180,
          child: TextField(
            controller: _controller,
            autofocus: true,
            decoration: const InputDecoration(isDense: true),
            onChanged: (text) {
              final date = _parseIso(_data.format, text);
              _commit(date);
            },
          ),
        ),
        IconButton(
          icon: Icon(
            _data.format == SemiDatePickerFormat.time
                ? Icons.access_time
                : Icons.calendar_today,
            size: 18,
          ),
          onPressed: _pick,
        ),
      ],
    );
  }
}
