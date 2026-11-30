// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/bracket_matching/browser/bracketMatching.ts @bfbf12b (429 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor` / `ITextModel` / services / `IEditorDecorationsCollection`
//     are erased interfaces; they stay `dynamic` carriers supplied by the
//     host editor.
//   - TS module-load registrations become the explicit lazy
//     [registerBracketMatching]; snapshots are exposed for truth replay.
//   - `ModelDecorationOptions.register` object literals are carried by
//     [BracketMatchingDecorationOptions].
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/theme/common/color_registry.dart' show registerColor;
import '../../../../platform/theme/common/theme_service.dart'
    show registerThemingParticipant, themeColorFromId;
import '../../../browser/editor_extensions_contracts.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        registerEditorAction,
        registerEditorContribution;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/editor_color_registry.dart'
    show editorBracketMatchForeground;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/model.dart'
    show OverviewRulerLane, TrackedRangeStickiness;

/// 1:1: `const overviewRulerBracketMatchForeground = registerColor(...)`.
final String overviewRulerBracketMatchForeground = registerColor(
  'editorOverviewRuler.bracketMatchForeground',
  '#A0A0A0',
  localize('overviewRulerBracketMatchForeground',
      'Overview ruler marker color for matching brackets.'),
);

/// 1:1: `class JumpToBracketAction extends EditorAction`.
class JumpToBracketAction extends EditorAction {
  @override
  String get id => 'editor.action.jumpToBracket';

  @override
  Object get label => localize2('smartSelect.jumpBracket', 'Go to Bracket');

  @override
  Object? get precondition => null;

  /// 1:1: the action's `kbOpts` object literal.
  static Map<String, Object?> get kbOpts => <String, Object?>{
        'kbExpr': EditorContextKeys.editorTextFocus,
        'primary': KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.Backslash,
        'weight': 0, // KeybindingWeight.EditorContrib
      };

  /// Snapshot of the source options object (for truth replay).
  Map<String, Object?> get sourceOptions => <String, Object?>{
        'id': id,
        'label': label,
        'precondition': null,
        'kbOpts': kbOpts,
      };

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    BracketMatchingController.get(editor)?.jumpToBracket();
  }
}

/// 1:1: `class SelectToBracketAction extends EditorAction`.
class SelectToBracketAction extends EditorAction {
  @override
  String get id => 'editor.action.selectToBracket';

  @override
  Object get label => localize2('smartSelect.selectToBracket', 'Select to Bracket');

  @override
  Object? get precondition => null;

  /// 1:1: the action's `metadata` object literal.
  static Map<String, Object?> get metadata => <String, Object?>{
        'description': localize2('smartSelect.selectToBracketDescription',
            'Select the text inside and including the brackets or curly braces'),
        'args': <Object?>[
          <String, Object?>{
            'name': 'args',
            'schema': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'selectBrackets': <String, Object?>{
                  'type': 'boolean',
                  'default': true,
                },
              },
            },
          },
        ],
      };

  /// Snapshot of the source options object (for truth replay).
  Map<String, Object?> get sourceOptions => <String, Object?>{
        'id': id,
        'label': label,
        'precondition': null,
        'metadata': metadata,
      };

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    bool selectBrackets = true;
    if (args is Map && args['selectBrackets'] == false) {
      selectBrackets = false;
    }
    BracketMatchingController.get(editor)?.selectToBracket(selectBrackets);
  }
}

/// 1:1: `class RemoveBracketsAction extends EditorAction`.
class RemoveBracketsAction extends EditorAction {
  @override
  String get id => 'editor.action.removeBrackets';

  @override
  Object get label => localize2('smartSelect.removeBrackets', 'Remove Brackets');

  @override
  Object? get precondition => null;

  /// 1:1: the action's `kbOpts` object literal.
  static Map<String, Object?> get kbOpts => <String, Object?>{
        'kbExpr': EditorContextKeys.editorTextFocus,
        'primary': KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.Backspace,
        'weight': 0, // KeybindingWeight.EditorContrib
      };

  /// Snapshot of the source options object (for truth replay).
  Map<String, Object?> get sourceOptions => <String, Object?>{
        'id': id,
        'label': label,
        'precondition': null,
        'kbOpts': kbOpts,
        'canTriggerInlineEdits': true,
      };

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    BracketMatchingController.get(editor)?.removeBrackets(this.id);
  }
}

/// 1:1: `type Brackets = [Range, Range]`.
typedef Brackets = List<Range>;

/// 1:1: `class BracketsData`.
class BracketsData {
  BracketsData(this.position, this.brackets, this.options);

  final Position position;
  final Brackets? brackets;
  final BracketMatchingDecorationOptions options;
}

/// 1:1: carrier of `ModelDecorationOptions.register({...})` literals.
class BracketMatchingDecorationOptions {
  BracketMatchingDecorationOptions({
    required this.description,
    required this.stickiness,
    required this.className,
    required this.inlineClassName,
    this.overviewRuler,
  });

  final String description;
  final int stickiness;
  final String className;
  final String inlineClassName;
  final Map<String, Object?>? overviewRuler;
}

/// 1:1: `export class BracketMatchingController extends Disposable`.
class BracketMatchingController extends Disposable {
  static const String ID = 'editor.contrib.bracketMatchingController';

  static BracketMatchingController? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as BracketMatchingController?;

  BracketMatchingController(this._editor) : super() {
    _lastBracketsData = <BracketsData>[];
    _lastVersionId = 0;
    _decorations = (_editor as dynamic).createDecorationsCollection();
    _updateBracketsSoon = register(
      RunOnceScheduler(() => _updateBrackets(), 50),
    );
    _matchBrackets = (_editor as dynamic).getOption(EditorOption.matchBrackets) as String;

    _updateBracketsSoon.schedule();
    register((_editor as dynamic).onDidChangeCursorPosition((Object e) {
      if (_matchBrackets == 'never') {
        // Early exit if nothing needs to be done!
        return;
      }
      _updateBracketsSoon.schedule();
    }));
    register((_editor as dynamic).onDidChangeModelContent((Object e) {
      _updateBracketsSoon.schedule();
    }));
    register((_editor as dynamic).onDidChangeModel((Object e) {
      _lastBracketsData = <BracketsData>[];
      _updateBracketsSoon.schedule();
    }));
    register((_editor as dynamic).onDidChangeModelLanguageConfiguration((Object e) {
      _lastBracketsData = <BracketsData>[];
      _updateBracketsSoon.schedule();
    }));
    register((_editor as dynamic).onDidChangeConfiguration((Object e) {
      if ((e as dynamic).hasChanged(EditorOption.matchBrackets)) {
        _matchBrackets =
            (_editor as dynamic).getOption(EditorOption.matchBrackets) as String;
        (_decorations as dynamic).clear();
        _lastBracketsData = <BracketsData>[];
        _lastVersionId = 0;
        _updateBracketsSoon.schedule();
      }
    }));
    register((_editor as dynamic).onDidBlurEditorWidget(() {
      _updateBracketsSoon.schedule();
    }));
    register((_editor as dynamic).onDidFocusEditorWidget(() {
      _updateBracketsSoon.schedule();
    }));
  }

  final Object _editor;
  late List<BracketsData> _lastBracketsData;
  int _lastVersionId = 0;
  late final Object _decorations;
  late final RunOnceScheduler _updateBracketsSoon;
  late String _matchBrackets;

  /// Replay hook for the 50ms scheduler (TS private field).
  RunOnceScheduler get updateBracketsSoonForReplay => _updateBracketsSoon;

  /// Replay hook for the decoration collection (TS private field).
  Object get decorationsForReplay => _decorations;

  static final BracketMatchingDecorationOptions
      _DECORATION_OPTIONS_WITH_OVERVIEW_RULER = BracketMatchingDecorationOptions(
    description: 'bracket-match-overview',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    className: 'bracket-match',
    inlineClassName: 'bracket-match-inline',
    overviewRuler: <String, Object?>{
      'color': themeColorFromId(overviewRulerBracketMatchForeground),
      'position': OverviewRulerLane.Center,
    },
  );

  static final BracketMatchingDecorationOptions
      _DECORATION_OPTIONS_WITHOUT_OVERVIEW_RULER =
      BracketMatchingDecorationOptions(
    description: 'bracket-match-no-overview',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    className: 'bracket-match',
    inlineClassName: 'bracket-match-inline',
  );

  /// 1:1: `public jumpToBracket(): void`.
  void jumpToBracket() {
    if (!(_editor as dynamic).hasModel()) {
      return;
    }

    final Object model = (_editor as dynamic).getModel() as Object;
    final List<Object?> newSelections =
        ((_editor as dynamic).getSelections() as List<Object?>).map((Object? raw) {
      final dynamic selection = raw;
      final Position position = selection.getStartPosition() as Position;

      final Brackets? brackets =
          (model as dynamic).bracketPairs.matchBracket(position) as Brackets?;
      Position? newCursorPosition;
      if (brackets != null) {
        if (brackets[0].containsPosition(position) &&
            !brackets[1].containsPosition(position)) {
          newCursorPosition = brackets[1].getStartPosition();
        } else if (brackets[1].containsPosition(position)) {
          newCursorPosition = brackets[0].getStartPosition();
        }
      } else {
        final Brackets? enclosingBrackets =
            (model as dynamic).bracketPairs.findEnclosingBrackets(position)
                as Brackets?;
        if (enclosingBrackets != null) {
          newCursorPosition = enclosingBrackets[1].getStartPosition();
        } else {
          final Object? nextBracket =
              (model as dynamic).bracketPairs.findNextBracket(position);
          if (nextBracket != null && (nextBracket as dynamic).range != null) {
            newCursorPosition =
                ((nextBracket as dynamic).range as Range).getStartPosition();
          }
        }
      }

      if (newCursorPosition != null) {
        return Selection(
          newCursorPosition.lineNumber,
          newCursorPosition.column,
          newCursorPosition.lineNumber,
          newCursorPosition.column,
        );
      }
      return Selection(position.lineNumber, position.column,
          position.lineNumber, position.column);
    }).toList();

    (_editor as dynamic).setSelections(newSelections);
    (_editor as dynamic).revealRange(newSelections[0]);
  }

  /// 1:1: `public selectToBracket(selectBrackets: boolean): void`.
  void selectToBracket(bool selectBrackets) {
    if (!(_editor as dynamic).hasModel()) {
      return;
    }

    final Object model = (_editor as dynamic).getModel() as Object;
    final List<Selection> newSelections = <Selection>[];

    ((_editor as dynamic).getSelections() as List<Object?>).forEach((Object? raw) {
      final dynamic selection = raw;
      final Position position = selection.getStartPosition() as Position;
      Brackets? brackets =
          (model as dynamic).bracketPairs.matchBracket(position) as Brackets?;

      if (brackets == null) {
        brackets = (model as dynamic).bracketPairs.findEnclosingBrackets(position)
            as Brackets?;
        if (brackets == null) {
          final Object? nextBracket =
              (model as dynamic).bracketPairs.findNextBracket(position);
          if (nextBracket != null && (nextBracket as dynamic).range != null) {
            brackets = (model as dynamic).bracketPairs.matchBracket(
                ((nextBracket as dynamic).range as Range).getStartPosition())
                as Brackets?;
          }
        }
      }

      Position? selectFrom;
      Position? selectTo;

      if (brackets != null) {
        brackets.sort((Range a, Range b) => Range.compareRangesUsingStarts(a, b));
        final Range open = brackets[0];
        final Range close = brackets[1];
        selectFrom = selectBrackets ? open.getStartPosition() : open.getEndPosition();
        selectTo = selectBrackets ? close.getEndPosition() : close.getStartPosition();

        if (close.containsPosition(position)) {
          final Position tmp = selectFrom;
          selectFrom = selectTo;
          selectTo = tmp;
        }
      }

      if (selectFrom != null && selectTo != null) {
        newSelections.add(Selection(
          selectFrom.lineNumber,
          selectFrom.column,
          selectTo.lineNumber,
          selectTo.column,
        ));
      }
    });

    if (newSelections.isNotEmpty) {
      (_editor as dynamic).setSelections(newSelections);
      (_editor as dynamic).revealRange(newSelections[0]);
    }
  }

  /// 1:1: `public removeBrackets(editSource?: string): void`.
  void removeBrackets([Object? editSource]) {
    if (!(_editor as dynamic).hasModel()) {
      return;
    }

    final Object model = (_editor as dynamic).getModel() as Object;
    ((_editor as dynamic).getSelections() as List<Object?>).forEach((Object? raw) {
      final dynamic selection = raw;
      final Position position = selection.getPosition() as Position;

      Brackets? brackets =
          (model as dynamic).bracketPairs.matchBracket(position) as Brackets?;
      if (brackets == null) {
        brackets = (model as dynamic).bracketPairs.findEnclosingBrackets(position)
            as Brackets?;
      }
      if (brackets != null) {
        (_editor as dynamic).pushUndoStop();
        (_editor as dynamic).executeEdits(editSource, <Object?>[
          <String, Object?>{'range': brackets[0], 'text': ''},
          <String, Object?>{'range': brackets[1], 'text': ''},
        ]);
        (_editor as dynamic).pushUndoStop();
      }
    });
  }

  /// 1:1: `private _updateBrackets(): void`.
  void _updateBrackets() {
    if (_matchBrackets == 'never') {
      return;
    }
    _recomputeBrackets();

    final List<Object?> newDecorations = <Object?>[];
    for (final BracketsData bracketData in _lastBracketsData) {
      final Brackets? brackets = bracketData.brackets;
      if (brackets != null) {
        newDecorations.add(<String, Object?>{
          'range': brackets[0],
          'options': bracketData.options,
        });
        newDecorations.add(<String, Object?>{
          'range': brackets[1],
          'options': bracketData.options,
        });
      }
    }

    (_decorations as dynamic).set(newDecorations);
  }

  /// 1:1: `private _recomputeBrackets(): void`.
  void _recomputeBrackets() {
    if (!(_editor as dynamic).hasModel() ||
        !(_editor as dynamic).hasWidgetFocus()) {
      _lastBracketsData = <BracketsData>[];
      _lastVersionId = 0;
      return;
    }

    final List<Object?> selections =
        (_editor as dynamic).getSelections() as List<Object?>;
    if (selections.length > 100) {
      _lastBracketsData = <BracketsData>[];
      _lastVersionId = 0;
      return;
    }

    final Object model = (_editor as dynamic).getModel() as Object;
    final int versionId = (model as dynamic).getVersionId() as int;
    List<BracketsData> previousData = <BracketsData>[];
    if (_lastVersionId == versionId) {
      previousData = _lastBracketsData;
    }

    final List<Position> positions = <Position>[];
    for (int i = 0, len = selections.length; i < len; i++) {
      final dynamic selection = selections[i];
      if (selection.isEmpty()) {
        positions.add(selection.getStartPosition() as Position);
      }
    }

    if (positions.length > 1) {
      positions.sort(Position.compare);
    }

    final List<BracketsData> newData = <BracketsData>[];
    int previousIndex = 0;
    final int previousLen = previousData.length;
    for (int i = 0, len = positions.length; i < len; i++) {
      final Position position = positions[i];

      while (previousIndex < previousLen &&
          previousData[previousIndex].position.isBefore(position)) {
        previousIndex++;
      }

      if (previousIndex < previousLen &&
          previousData[previousIndex].position.equals(position)) {
        newData.add(previousData[previousIndex]);
      } else {
        Brackets? brackets = (model as dynamic)
            .bracketPairs
            .matchBracket(position, 20) as Brackets?;
        BracketMatchingDecorationOptions options =
            BracketMatchingController._DECORATION_OPTIONS_WITH_OVERVIEW_RULER;
        if (brackets == null && _matchBrackets == 'always') {
          brackets = (model as dynamic)
              .bracketPairs
              .findEnclosingBrackets(position, 20) as Brackets?;
          options =
              BracketMatchingController._DECORATION_OPTIONS_WITHOUT_OVERVIEW_RULER;
        }
        newData.add(BracketsData(position, brackets, options));
      }
    }

    _lastBracketsData = newData;
    _lastVersionId = versionId;
  }
}

// ---------------------------------------------------------------------------
// Registration (TS module-level side effects, now explicit and lazy).
// ---------------------------------------------------------------------------

final List<List<Object?>> bracketMatchingRegisteredContributions =
    <List<Object?>>[];
final List<EditorAction> bracketMatchingRegisteredActions = <EditorAction>[];
final List<List<Object?>> bracketMatchingRegisteredColors = <List<Object?>>[];
final List<List<Object?>> bracketMatchingRegisteredMenuItems =
    <List<Object?>>[];
final List<List<Object?>> bracketMatchingRegisteredDecorationOptions =
    <List<Object?>>[];

/// The 1:1 theming participant, exposed for truth replay.
void Function(Object theme, Object collector, Object environment)?
    bracketMatchingThemingParticipant;

bool _bracketMatchingRegistered = false;

/// 1:1: module-load `registerEditorContribution` / `registerEditorAction` /
/// `MenuRegistry.appendMenuItem` / `registerThemingParticipant`.
void registerBracketMatching() {
  if (_bracketMatchingRegistered) return;
  _bracketMatchingRegistered = true;

  // 1:1: `EditorContributionInstantiation.AfterFirstRender` (value 2).
  const int afterFirstRender = EditorContributionInstantiation.AfterRender;
  registerEditorContribution(BracketMatchingController.ID,
      BracketMatchingController, afterFirstRender);
  bracketMatchingRegisteredContributions.add(<Object?>[
    BracketMatchingController.ID,
    'BracketMatchingController',
    afterFirstRender,
  ]);

  final SelectToBracketAction selectToBracketAction = SelectToBracketAction();
  final JumpToBracketAction jumpToBracketAction = JumpToBracketAction();
  final RemoveBracketsAction removeBracketsAction = RemoveBracketsAction();
  registerEditorAction(selectToBracketAction);
  registerEditorAction(jumpToBracketAction);
  registerEditorAction(removeBracketsAction);
  bracketMatchingRegisteredActions
    ..add(selectToBracketAction)
    ..add(jumpToBracketAction)
    ..add(removeBracketsAction);

  bracketMatchingRegisteredColors.add(<Object?>[
    overviewRulerBracketMatchForeground,
    '#A0A0A0',
    localize('overviewRulerBracketMatchForeground',
        'Overview ruler marker color for matching brackets.'),
  ]);

  const String menuId = 'MenubarGoMenu';
  bracketMatchingRegisteredMenuItems.add(<Object?>[
    menuId,
    '5_infile_nav',
    'editor.action.jumpToBracket',
    localize(
        <String, Object?>{
          'key': 'miGoToBracket',
          'comment': <Object?>['&& denotes a mnemonic'],
        },
        'Go to &&Bracket'),
    2,
  ]);

  void themingParticipant(Object theme, Object collector, Object environment) {
    final Object? bracketMatchForeground =
        (theme as dynamic).getColor(editorBracketMatchForeground);
    if (bracketMatchForeground != null) {
      (collector as dynamic).addRule(
          '.monaco-editor .bracket-match-inline { color: $bracketMatchForeground !important; }');
    }
  }

  registerThemingParticipant(themingParticipant);
  bracketMatchingThemingParticipant = themingParticipant;

  final BracketMatchingDecorationOptions withOverview =
      BracketMatchingController._DECORATION_OPTIONS_WITH_OVERVIEW_RULER;
  final BracketMatchingDecorationOptions withoutOverview =
      BracketMatchingController._DECORATION_OPTIONS_WITHOUT_OVERVIEW_RULER;
  bracketMatchingRegisteredDecorationOptions
    ..add(<Object?>[
      withOverview.description,
      withOverview.stickiness,
      withOverview.className,
      withOverview.inlineClassName,
      <Object?>[
        (withOverview.overviewRuler!['color'] as Map<String, Object?>)['id'],
        withOverview.overviewRuler!['position'],
      ],
    ])
    ..add(<Object?>[
      withoutOverview.description,
      withoutOverview.stickiness,
      withoutOverview.className,
      withoutOverview.inlineClassName,
      null,
    ]);
}
