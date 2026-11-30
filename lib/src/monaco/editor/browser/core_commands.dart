// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/coreCommands.ts @bfbf12b
// (2178 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `IViewModel` / editor / command registry are dynamic handles; the
//     *command table* (ids, static args, keybindings) and the scroll-position
//     arithmetic (`_computeDesiredScrollTop` / `_computeDesiredScrollLeft` /
//     `determineScrollMethod`) are translated 1:1 and replayable.
//   * `CursorMove_` / `CursorMoveCommands` / `ColumnSelection` / `DeleteOperations`
//     / `TypeOperations` / `EnterOperation` are the already-ported modules.
//   * `registerEditorCommand` / `registerColumnSelection` /
//     `registerOverwritableCommand` are performed by the contribution layer;
//     the port exposes the descriptors they need.
// ---------------------------------------------------------------------------

import '../common/core/position.dart' show Position;

/// 1:1: `CursorMove_.Direction` (the subset `coreCommands` switches on).
abstract final class CursorMoveDirection {
  static const int left = 0;
  static const int right = 1;
  static const int up = 2;
  static const int down = 3;
  static const int prevBlankLine = 4;
  static const int nextBlankLine = 5;
  static const int wrappedLineStart = 6;
  static const int wrappedLineFirstNonWhitespaceCharacter = 7;
  static const int wrappedLineColumnCenter = 8;
  static const int wrappedLineEnd = 9;
  static const int wrappedLineLastNonWhitespaceCharacter = 10;
  static const int viewPortTop = 11;
  static const int viewPortCenter = 12;
  static const int viewPortBottom = 13;
  static const int viewPortIfOutside = 14;
}

/// 1:1: `EditorScroll_.Direction` / `EditorScroll_.Unit` (raw + parsed).
abstract final class EditorScrollDirection {
  static const String up = 'up';
  static const String down = 'down';
  static const String left = 'left';
  static const String right = 'right';
}

/// 1:1: `EditorScroll_.Unit`.
abstract final class EditorScrollUnit {
  static const String line = 'line';
  static const String wrappedLine = 'wrappedLine';
  static const String page = 'page';
  static const String halfPage = 'halfPage';
  static const String editor = 'editor';
  static const String column = 'column';
}

/// 1:1: `EditorScroll_.ParsedArguments`.
class EditorScrollParsedArguments {
  const EditorScrollParsedArguments({
    required this.direction,
    required this.unit,
    required this.value,
    required this.revealCursor,
    this.select = false,
    this.noHistory = false,
  });

  final String direction;
  final String unit;
  final num value;
  final bool revealCursor;
  final bool select;
  final bool noHistory;
}

/// 1:1: `NavigationCommandRevealType`.
abstract final class NavigationCommandRevealType {
  static const int minimal = 0;
  static const int minimalExceptMove = 1;
  static const int special = 2;
}

/// JS property read for object-or-map shaped carriers.
Object? _prop(Object? target, String name) {
  if (target == null) {
    return null;
  }
  if (target is Map) {
    return target[name];
  }
  try {
    return (target as dynamic).toJson()[name];
  } catch (_) {
    return null;
  }
}

/// 1:1: `determineScrollMethod(args)` — returns `'horizontal'` /
/// `'vertical'` / null (incompatible unit+direction).
String? determineScrollMethod(EditorScrollParsedArguments args) {
  const List<String> horizontalUnits = <String>[EditorScrollUnit.column];
  const List<String> verticalUnits = <String>[
    EditorScrollUnit.line,
    EditorScrollUnit.wrappedLine,
    EditorScrollUnit.page,
    EditorScrollUnit.halfPage,
    EditorScrollUnit.editor,
  ];
  const List<String> horizontalDirections = <String>[
    EditorScrollDirection.left,
    EditorScrollDirection.right,
  ];
  const List<String> verticalDirections = <String>[
    EditorScrollDirection.up,
    EditorScrollDirection.down,
  ];

  if (horizontalUnits.contains(args.unit) &&
      horizontalDirections.contains(args.direction)) {
    return 'horizontal';
  }
  if (verticalUnits.contains(args.unit) &&
      verticalDirections.contains(args.direction)) {
    return 'vertical';
  }
  return null;
}

/// 1:1: `_computeDesiredScrollTop(viewModel, args)`.
///
/// `viewModel` is a dynamic handle exposing `viewLayout`, `model`,
/// `cursorConfig` and `coordinatesConverter`.
num computeDesiredScrollTop(dynamic viewModel, EditorScrollParsedArguments args) {
  final dynamic vm = viewModel;

  if (args.unit == EditorScrollUnit.line) {
    // scrolling by model lines
    final Object? futureViewport =
        (vm.viewLayout as dynamic).getFutureViewport();
    final Object? visibleViewRange = (vm as dynamic)
        .getCompletelyVisibleViewRangeAtScrollTop(
            _prop(futureViewport, 'top') as num);
    final Object? visibleModelRange = (vm.coordinatesConverter as dynamic)
        .convertViewRangeToModelRange(visibleViewRange);

    int desiredTopModelLineNumber;
    final int visibleStartLine =
        _prop(visibleModelRange, 'startLineNumber') as int;
    if (args.direction == EditorScrollDirection.up) {
      // must go x model lines up
      desiredTopModelLineNumber =
          _maxInt(1, visibleStartLine - args.value.toInt());
    } else {
      // must go x model lines down
      desiredTopModelLineNumber = _minInt(
          vm.model.getLineCount() as int,
          visibleStartLine + args.value.toInt());
    }

    final Object? viewPosition = (vm.coordinatesConverter as dynamic)
        .convertModelPositionToViewPosition(
            Position(desiredTopModelLineNumber, 1));
    return (vm.viewLayout as dynamic).getVerticalOffsetForLineNumber(
        _prop(viewPosition, 'lineNumber') as int) as num;
  }

  if (args.unit == EditorScrollUnit.editor) {
    int desiredTopModelLineNumber = 0;
    if (args.direction == EditorScrollDirection.down) {
      desiredTopModelLineNumber = (vm.model.getLineCount() as int) -
          (vm.cursorConfig.pageSize as int);
    }
    return (vm.viewLayout as dynamic)
        .getVerticalOffsetForLineNumber(desiredTopModelLineNumber) as num;
  }

  num noOfLines;
  if (args.unit == EditorScrollUnit.page) {
    noOfLines = (vm.cursorConfig.pageSize as num) * args.value;
  } else if (args.unit == EditorScrollUnit.halfPage) {
    noOfLines = _roundNum((vm.cursorConfig.pageSize as num) / 2) * args.value;
  } else {
    noOfLines = args.value;
  }
  final num deltaLines =
      (args.direction == EditorScrollDirection.up ? -1 : 1) * noOfLines;
  return ((vm.viewLayout as dynamic).getCurrentScrollTop() as num) +
      deltaLines * (vm.cursorConfig.lineHeight as num);
}

/// 1:1: `_computeDesiredScrollLeft(viewModel, args)`.
num computeDesiredScrollLeft(dynamic viewModel, EditorScrollParsedArguments args) {
  final dynamic vm = viewModel;
  final num deltaColumns =
      (args.direction == EditorScrollDirection.left ? -1 : 1) * args.value;
  return ((vm.viewLayout as dynamic).getCurrentScrollLeft() as num) +
      deltaColumns * (vm.cursorConfig.typicalHalfwidthCharacterWidth as num);
}

int _maxInt(int a, int b) => a > b ? a : b;

int _minInt(int a, int b) => a < b ? a : b;

/// JS `Math.round` (half-up toward +∞).
num _roundNum(num value) => (value + 0.5).floorToDouble();

/// 1:1: a core editor command descriptor (`id` + static args + keybinding).
class CoreCommandDescriptor {
  const CoreCommandDescriptor({
    required this.id,
    this.staticArgs,
    this.primary = 0,
    this.linuxPrimary,
    this.winPrimary,
    this.macPrimary,
    this.precondition,
  });

  final String id;
  final Map<String, Object?>? staticArgs;
  final int primary;
  final int? linuxPrimary;
  final int? winPrimary;
  final int? macPrimary;
  final Object? precondition;

  Map<String, Object?> toJson() => <String, Object?>{'id': id};
}

/// 1:1: `Constants.PAGE_SIZE_MARKER` (`-1` marks "use page size").
const int pageSizeMarker = -1;

/// 1:1: `CursorMoveBasedCommand.runCoreEditorCommand`'s static-args expansion.
///
/// `-1` in `value` means "use the dynamic pageSize (or the configured one)".
Map<String, Object?> expandCursorMoveBasedArgs(
  Map<String, Object?> staticArgs, {
  num? dynamicPageSize,
  required num configuredPageSize,
}) {
  if (staticArgs['value'] != pageSizeMarker) {
    return staticArgs;
  }
  return <String, Object?>{
    'direction': staticArgs['direction'],
    'unit': staticArgs['unit'],
    'select': staticArgs['select'],
    'value': (dynamicPageSize != null && dynamicPageSize != 0)
        ? dynamicPageSize
        : configuredPageSize,
  };
}

/// 1:1: `CursorMoveImpl._move`'s direction dispatch — which helper runs.
String? cursorMoveDispatch(int direction) {
  switch (direction) {
    case CursorMoveDirection.left:
    case CursorMoveDirection.right:
    case CursorMoveDirection.up:
    case CursorMoveDirection.down:
    case CursorMoveDirection.prevBlankLine:
    case CursorMoveDirection.nextBlankLine:
    case CursorMoveDirection.wrappedLineStart:
    case CursorMoveDirection.wrappedLineFirstNonWhitespaceCharacter:
    case CursorMoveDirection.wrappedLineColumnCenter:
    case CursorMoveDirection.wrappedLineEnd:
    case CursorMoveDirection.wrappedLineLastNonWhitespaceCharacter:
      return 'simpleMove';
    case CursorMoveDirection.viewPortTop:
    case CursorMoveDirection.viewPortBottom:
    case CursorMoveDirection.viewPortCenter:
    case CursorMoveDirection.viewPortIfOutside:
      return 'viewportMove';
    default:
      return null;
  }
}

/// 1:1: `_runCursorMove`'s effective selection source.
String effectiveCursorMoveSource(String? source, bool noHistory) =>
    noHistory ? 'PROGRAMMATIC' : (source ?? '');

/// 1:1: the 31 `cursor*` command ids registered by `coreCommands`.
const List<String> coreCursorCommandIds = <String>[
  'cursorBottom',
  'cursorBottomSelect',
  'cursorColumnSelectDown',
  'cursorColumnSelectLeft',
  'cursorColumnSelectPageDown',
  'cursorColumnSelectPageUp',
  'cursorColumnSelectRight',
  'cursorColumnSelectUp',
  'cursorDown',
  'cursorDownSelect',
  'cursorEnd',
  'cursorEndSelect',
  'cursorHome',
  'cursorHomeSelect',
  'cursorLeft',
  'cursorLeftSelect',
  'cursorLineEnd',
  'cursorLineEndSelect',
  'cursorLineStart',
  'cursorLineStartSelect',
  'cursorMove',
  'cursorPageDown',
  'cursorPageDownSelect',
  'cursorPageUp',
  'cursorPageUpSelect',
  'cursorRight',
  'cursorRightSelect',
  'cursorTop',
  'cursorTopSelect',
  'cursorUp',
  'cursorUpSelect',
];

/// 1:1: the scroll command ids.
const List<String> coreScrollCommandIds = <String>[
  'editorScroll',
  'scrollLineUp',
  'scrollLineDown',
  'scrollPageUp',
  'scrollPageDown',
];

/// 1:1: `ScrollLineUp` / `ScrollLineDown` / `ScrollPageUp` / `ScrollPageDown`
/// forward to `EditorScroll` with these fixed args.
CoreCommandDescriptor scrollCommandForward(
        String id, String direction, String unit) =>
    CoreCommandDescriptor(
      id: id,
      staticArgs: <String, Object?>{
        'to': direction,
        'by': unit,
        'value': 1,
        'revealCursor': false,
        'select': false,
      },
    );

/// 1:1: `registerColumnSelection(id, keybinding)` — the column-selection
/// command ids (four directions × {plain, paged}).
const List<String> columnSelectionCommandIds = <String>[
  'cursorColumnSelectLeft',
  'cursorColumnSelectRight',
  'cursorColumnSelectUp',
  'cursorColumnSelectDown',
  'cursorColumnSelectPageUp',
  'cursorColumnSelectPageDown',
];

/// 1:1: `columnSelectionCondition` — the context-key expression gating column
/// selection (kept as its source string form).
const String columnSelectionCondition =
    'editorTextFocus && !editorReadonly && textInputFocus';
