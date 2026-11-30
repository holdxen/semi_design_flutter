// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/quickAccess/browser/gotoLineQuickAccess.ts
// (245 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/lifecycle.dart' show DisposableStore, IDisposable, toDisposable;
import '../../../../nls.dart' show localize;
import '../../../../platform/quickinput/common/quick_input.dart'
    show QuickInputButtonLocation;
import '../../../../platform/storage/common/storage.dart'
    show StorageScope, StorageTarget;
import '../../../browser/editor_browser.dart' show getCodeEditor;
import '../../../common/config/editor_options.dart'
    show EditorOption, RenderLineNumbersType;
import '../../../common/core/cursor_columns.dart' show CursorColumns;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/editor_common.dart' show ScrollType;
import '../../quickAccess/browser/editor_navigation_quick_access.dart'
    show
        AbstractEditorNavigationQuickAccessProvider,
        GotoLocationOptions,
        IEditorNavigationQuickAccessOptions,
        IQuickAccessTextEditorContext;

/// 1:1: `interface IGotoLineQuickPickItem` (erased carrier).
class IGotoLineQuickPickItem {
  IGotoLineQuickPickItem({
    this.lineNumber,
    this.column,
    required this.label,
    this.ariaLabel,
  });

  int? lineNumber;
  int? column;
  final String label;
  final String? ariaLabel;
}

/// 1:1: `export abstract class AbstractGotoLineQuickAccessProvider`.
abstract class AbstractGotoLineQuickAccessProvider
    extends AbstractEditorNavigationQuickAccessProvider {
  AbstractGotoLineQuickAccessProvider()
      : super(IEditorNavigationQuickAccessOptions(canAcceptInBackground: true));

  static const String GO_TO_LINE_PREFIX = ':';
  static const String GO_TO_OFFSET_PREFIX = '::';
  static const String _ZERO_BASED_OFFSET_STORAGE_KEY = 'gotoLine.useZeroBasedOffset';

  Object get storageService;

  bool get useZeroBasedOffset =>
      (storageService as dynamic).getBoolean(
          _ZERO_BASED_OFFSET_STORAGE_KEY, StorageScope.APPLICATION, false) as bool;

  set useZeroBasedOffset(bool value) {
    (storageService as dynamic).store(
      _ZERO_BASED_OFFSET_STORAGE_KEY,
      value,
      StorageScope.APPLICATION,
      StorageTarget.USER,
    );
  }

  @override
  IDisposable provideWithoutTextEditor(Object picker, CancellationToken token) {
    final String label = localize(
        'gotoLine.noEditor',
        'Open a text editor first to go to a line or an offset.',
        const <Object?>[]);
    (picker as dynamic).items = <Object>[IGotoLineQuickPickItem(label: label)];
    (picker as dynamic).ariaLabel = label;
    return DisposableStore();
  }

  @override
  IDisposable provideWithTextEditor(
    IQuickAccessTextEditorContext context,
    Object picker,
    CancellationToken token, [
    Object? runOptions,
  ]) {
    final Object editor = context.editor;
    final DisposableStore disposables = DisposableStore();

    (picker as dynamic).ariaLabel = localize(
      'gotoLine.ariaLabel',
      'Go to line. Type a line number, optionally followed by colon and column number.',
      const <Object?>[],
    );

    disposables.add((picker as dynamic).onDidAccept((Object event) {
      final List<dynamic> selected = ((picker as dynamic).selectedItems as List<dynamic>);
      if (selected.isNotEmpty) {
        final dynamic item = selected[0];
        if (item.lineNumber == null) return;
        gotoLocation(
          context,
          GotoLocationOptions(
            range: toRange(item.lineNumber as int, item.column as int),
            keyMods: (picker as dynamic).keyMods as dynamic,
            preserveFocus: (event as dynamic).inBackground as bool?,
          ),
        );
        if (!(event as dynamic).inBackground) {
          (picker as dynamic).hide();
        }
      }
    }) as dynamic);

    final Object offsetButton = <String, Object?>{
      'iconClass': 'codicon-indexZero',
      'tooltip': localize('gotoLineToggleButton', 'Toggle Zero-Based Offset',
          const <Object?>[]),
      'location': QuickInputButtonLocation.Input,
      'toggle': <String, Object?>{'checked': useZeroBasedOffset},
    };

    void updatePickerAndEditor() {
      final String inputText = ((picker as dynamic).value as String)
          .trim()
          .substring(GO_TO_LINE_PREFIX.length);
      final Map<String, Object?> parsed = parsePosition(editor, inputText);
      final int? lineNumber = parsed['lineNumber'] as int?;
      final int? column = parsed['column'] as int?;
      (picker as dynamic).buttons = parsed['inOffsetMode'] == true
          ? <Object>[offsetButton]
          : <Object>[];
      (picker as dynamic).items = <Object>[
        IGotoLineQuickPickItem(
          lineNumber: lineNumber,
          column: column,
          label: parsed['label'] as String,
          ariaLabel: lineNumber != null
              ? localize(
                  'gotoLine.itemAriaLabel',
                  'Go to line {0}, column {1}. Press Enter to navigate.',
                  <Object?>[lineNumber, column ?? 1],
                )
              : parsed['label'] as String,
        ),
      ];
      if (lineNumber == null) {
        clearDecorations(editor);
        return;
      }
      final IRange range = toRange(lineNumber, column ?? 1);
      (editor as dynamic).revealRangeInCenter(range, ScrollType.Smooth);
      addDecorations(editor, range);
    }

    disposables.add((picker as dynamic).onDidTriggerButton((Object button) {
      if (identical(button, offsetButton)) {
        useZeroBasedOffset = (button as dynamic).toggle?.checked ?? !useZeroBasedOffset;
        updatePickerAndEditor();
      }
    }) as dynamic);

    updatePickerAndEditor();
    disposables.add((picker as dynamic).onDidChangeValue(() {
      updatePickerAndEditor();
    }) as dynamic);

    final Object? codeEditor = getCodeEditor(editor);
    if (codeEditor != null) {
      final Object options = (codeEditor as dynamic).getOptions();
      final Object lineNumbers = (options as dynamic).get(EditorOption.lineNumbers);
      if ((lineNumbers as dynamic).renderType == RenderLineNumbersType.relative) {
        (codeEditor as dynamic).updateOptions(<String, Object?>{'lineNumbers': 'on'});
        disposables.add(toDisposable(() {
          (codeEditor as dynamic)
              .updateOptions(<String, Object?>{'lineNumbers': 'relative'});
        }));
      }
    }

    return disposables;
  }

  IRange toRange([int lineNumber = 1, int column = 1]) =>
      Range(lineNumber, column, lineNumber, column);

  /// 1:1: `protected parsePosition`.
  Map<String, Object?> parsePosition(Object editor, String value) {
    final Object? model = getModel(editor);
    if (model == null) {
      return <String, Object?>{
        'label': localize(
          'gotoLine.noEditor',
          'Open a text editor first to go to a line or an offset.',
          const <Object?>[],
        ),
      };
    }

    if (value.startsWith(':')) {
      int? offset = int.tryParse(value.substring(1));
      final int maxOffset = (model as dynamic).getValueLength() as int;
      if (offset == null) {
        return <String, Object?>{
          'inOffsetMode': true,
          'label': useZeroBasedOffset
              ? localize(
                  'gotoLine.offsetPromptZero',
                  'Type a character position to go to (from 0 to {0}).',
                  <Object?>[maxOffset - 1],
                )
              : localize(
                  'gotoLine.offsetPrompt',
                  'Type a character position to go to (from 1 to {0}).',
                  <Object?>[maxOffset],
                ),
        };
      }
      final bool reverse = offset < 0;
      if (!useZeroBasedOffset) {
        offset -= offset.sign;
      }
      if (reverse) {
        offset += maxOffset;
      }
      final Object pos = (model as dynamic).getPositionAt(offset);
      final int visibleColumn = CursorColumns.visibleColumnFromColumn(
            (model as dynamic).getLineContent((pos as dynamic).lineNumber) as String,
            (pos as dynamic).column as int,
            (model as dynamic).getOptions().tabSize as int,
          ) +
          1;
      return <String, Object?>{
        'lineNumber': (pos as dynamic).lineNumber,
        'column': (pos as dynamic).column,
        'inOffsetMode': true,
        'label': localize(
          'gotoLine.goToPosition',
          "Press 'Enter' to go to line {0} at column {1}.",
          <Object?>[(pos as dynamic).lineNumber, visibleColumn],
        ),
      };
    }

    final List<String> parts = value.split(RegExp(r',|:|#'));
    final int maxLine = (model as dynamic).getLineCount() as int;
    final int? parsedLine = int.tryParse(parts.isNotEmpty ? parts[0].trim() : '');
    if (parts.length < 1 || parsedLine == null) {
      return <String, Object?>{
        'label': localize(
          'gotoLine.linePrompt',
          'Type a line number to go to (from 1 to {0}).',
          <Object?>[maxLine],
        ),
      };
    }
    int lineNumber = parsedLine >= 0 ? parsedLine : (maxLine + 1) + parsedLine;
    lineNumber = lineNumber.clamp(1, maxLine);

    final int tabSize = (model as dynamic).getOptions().tabSize as int;
    final String lineContent = (model as dynamic).getLineContent(lineNumber) as String;
    final int maxColumn = CursorColumns.visibleColumnFromColumn(
          lineContent,
          (model as dynamic).getLineMaxColumn(lineNumber) as int,
          tabSize,
        ) +
        1;

    final int? parsedColumn =
        int.tryParse(parts.length >= 2 ? parts[1].trim() : '');
    if (parts.length < 2 || parsedColumn == null) {
      return <String, Object?>{
        'lineNumber': lineNumber,
        'column': 1,
        'label': parts.length < 2
            ? localize(
                'gotoLine.lineColumnPrompt',
                "Press 'Enter' to go to line {0} or enter colon : to add a column number.",
                <Object?>[lineNumber],
              )
            : localize(
                'gotoLine.columnPrompt',
                "Press 'Enter' to go to line {0} or enter a column number (from 1 to {1}).",
                <Object?>[lineNumber, maxColumn],
              ),
      };
    }
    int column = parsedColumn >= 0 ? parsedColumn : maxColumn + parsedColumn;
    column = column.clamp(1, maxColumn);
    final int realColumn = CursorColumns.columnFromVisibleColumn(
        lineContent, column - 1, tabSize);
    return <String, Object?>{
      'lineNumber': lineNumber,
      'column': realColumn,
      'label': localize(
        'gotoLine.goToPosition',
        "Press 'Enter' to go to line {0} at column {1}.",
        <Object?>[lineNumber, column],
      ),
    };
  }
}
