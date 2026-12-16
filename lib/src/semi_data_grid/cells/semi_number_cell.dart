// Port of `packages/core/src/cells/number-cell.tsx`.
import '../common/semi_utils.dart';
import '../internal/data_grid/render/semi_draw_text.dart';
import '../internal/data_grid/render/semi_draw_text.dart' as text;
import '../internal/data_grid_overlay_editor/private/semi_number_overlay_editor.dart';
import 'semi_cell_types.dart';

/// JS `Number.parseFloat` leading-number extraction (`"42abc"` → 42,
/// `"1,234"` → 1, no leading number → null/NaN).
final RegExp _jsParseFloatPattern = RegExp(
  r'^[+-]?(?:Infinity|(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)',
);

num? _jsParseFloat(String input) {
  final match = _jsParseFloatPattern.firstMatch(input.trimLeft());
  if (match == null) return null;
  return double.tryParse(match.group(0)!);
}

/// `numberCellRenderer` (`cells/number-cell.tsx:11-...`).
class SemiNumberCellRenderer extends SemiCellRenderer {
  const SemiNumberCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.number;

  @override
  bool needsHoverFor(SemiGridCell cell) =>
      cell is SemiNumberCell && cell.hoverEffect;

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiNumberCell;
    if (cell.hoverEffect && args.hoverAmount > 0) {
      drawEditHoverIndicator(args, cell.displayData, cell.hoverEffectTheme);
    }
    drawTextCell(args, cell.displayData, contentAlign: cell.contentAlign);
  }

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) =>
      text.measureTextWidth(
        (cell as SemiNumberCell).displayData,
        theme,
        metrics,
      ) +
      theme.cellHorizontalPadding * 2;

  /// `provideEditor` (`number-cell.tsx:33-47`).
  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiNumberCell;
      return SemiNumberOverlayEditor(
        value: value.data,
        disabled: value.readonly,
        highlight: props.isHighlighted,
        fixedDecimals: value.fixedDecimals,
        allowNegative: value.allowNegative,
        // `thousandSeparator ?? getThousandSeprator()`; an explicit `false`
        // disables the grouping (an empty separator here), a string uses that
        // separator, and null leaves the editor's locale default.
        thousandSeparator: switch (value.thousandSeparator) {
          false => '',
          final String separator => separator,
          _ => null,
        },
        decimalSeparator: value.decimalSeparator,
        // Upstream only writes `data` (`number-cell.tsx:45`); `displayData`
        // has to follow here or the cell keeps showing the old number, which
        // is why the text editor does the same pair.
        onChange: (n) => props.onChange(
          value.copyWith(
            data: n,
            displayData: semiNumberToDisplay(n, value.fixedDecimals),
          ),
        ),
      );
    });
  }

  /// `onDelete` (`number-cell.tsx`): `{ ...c, data: undefined }`.
  @override
  SemiGridCell? onDelete(SemiGridCell cell) =>
      (cell as SemiNumberCell).copyWith(clearData: true, displayData: '');

  /// `onPaste` (`number-cell.tsx`): raw number or `parseFloat` (leading-number
  /// extraction), keeping the pasted display string when the clipboard
  /// provides one.
  @override
  SemiGridCell? onPaste(
    String toPaste,
    SemiGridCell cell,
    SemiPasteDetails details,
  ) {
    final numberCell = cell as SemiNumberCell;
    final raw = details.rawValue;
    final num? newNumber = raw is num
        ? raw
        : _jsParseFloat(raw is String ? raw : toPaste);
    if (newNumber == null) return null;
    if (newNumber == numberCell.data) return null;
    return numberCell.copyWith(
      data: newNumber,
      displayData: details.formattedString ?? numberCell.displayData,
    );
  }

  @override
  String getAccessibilityString(SemiGridCell cell) =>
      '${(cell as SemiNumberCell).data ?? ''}';
}
