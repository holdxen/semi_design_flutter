import 'package:flutter/material.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `{value, label}` option of `DropdownCellProps` (`dropdown-cell.tsx:21-23`).
@immutable
class SemiDropdownOption {
  const SemiDropdownOption({required this.value, required this.label});

  final String value;
  final String label;
}

/// `DropdownCellProps` (`dropdown-cell.tsx:25-29`).
@immutable
class SemiDropdownCellData {
  const SemiDropdownCellData({
    required this.value,
    required this.allowedValues,
  });

  final String? value;

  /// Each entry is a `String`, a [SemiDropdownOption], or null.
  final List<Object?> allowedValues;

  SemiDropdownCellData copyWith({String? value, bool clearValue = false}) =>
      SemiDropdownCellData(
        value: clearValue ? null : value ?? this.value,
        allowedValues: allowedValues,
      );
}

String? _optionValue(Object? option) {
  if (option == null) return null;
  if (option is String) return option;
  if (option is SemiDropdownOption) return option.value;
  return null;
}

String? _optionLabel(Object? option) {
  if (option == null) return null;
  if (option is String) return option;
  if (option is SemiDropdownOption) return option.label;
  return null;
}

/// `DropdownCell` (`dropdown-cell.tsx:31`).
class SemiDropdownCell extends SemiCustomCell<SemiDropdownCellData> {
  const SemiDropdownCell({
    required SemiDropdownCellData data,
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
  SemiDropdownCell withSpan(SemiSpan span) => SemiDropdownCell(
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

/// `DropdownCell` renderer (`dropdown-cell.tsx:198-235`).
class SemiDropdownCellRenderer
    extends SemiCustomRenderer<SemiDropdownCellData> {
  const SemiDropdownCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiDropdownCellData;

  @override
  SemiDropdownCellData? onPasteData(String toPaste, SemiDropdownCellData data) {
    final valid = data.allowedValues.any(
      (option) => _optionValue(option) == toPaste,
    );
    return valid ? data.copyWith(value: toPaste) : data;
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiDropdownCellData>;
    final data = cell.data;
    Object? found;
    for (final option in data.allowedValues) {
      if (_optionValue(option) == data.value) {
        found = option;
        break;
      }
    }
    final displayText = _optionLabel(found) ?? '';
    if (displayText.isEmpty) return;
    final theme = args.theme;
    final metrics = args.metrics ?? SemiTextMetrics();
    final painter = metrics.painter(
      displayText,
      theme.baseTextStyle.copyWith(color: theme.textDark),
    );
    painter.paint(
      args.canvas,
      Offset(
        args.rect.x + theme.cellHorizontalPadding,
        args.rect.y + args.rect.height / 2 - painter.height / 2,
      ),
    );
  }

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) {
    final data = (cell as SemiCustomCell<SemiDropdownCellData>).data;
    return (data.value == null
            ? 0
            : metrics.width(data.value!, theme.baseTextStyle)) +
        theme.cellHorizontalPadding * 2;
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiCustomCell<SemiDropdownCellData>;
      final data = value.data;
      if (value.readonly) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.5),
          child: Text(_optionLabel(_findOption(data)) ?? ''),
        );
      }
      final options = <String?>[
        for (final option in data.allowedValues) _optionValue(option),
      ];
      final current = options.contains(data.value) ? data.value : null;
      return DropdownButton<String?>(
        value: current,
        isExpanded: true,
        items: [
          for (final option in data.allowedValues)
            DropdownMenuItem<String?>(
              value: _optionValue(option),
              child: Text(_optionLabel(option) ?? ''),
            ),
        ],
        onChanged: (next) {
          final newValue = value.copyWith(
            data: data.copyWith(value: next, clearValue: next == null),
          );
          props.onChange(newValue);
          props.onFinishedEditing(newValue, null);
        },
      );
    }, disablePadding: true);
  }
}

Object? _findOption(SemiDropdownCellData data) {
  for (final option in data.allowedValues) {
    if (_optionValue(option) == data.value) return option;
  }
  return null;
}
