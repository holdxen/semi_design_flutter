// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/smartSelect/browser/smartSelect.ts
// (320 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased TS interfaces -> local carriers; `ICodeEditor` etc. are
// read via `as dynamic`; `SelectionRange` comes from wordSelections.dart.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' as arrays;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/actions/common/actions.dart' show MenuId;
import '../../../../platform/commands/common/commands.dart'
    show CommandsRegistry;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        IActionOptions,
        ServicesAccessor,
        registerEditorAction,
        registerEditorContribution;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
import '../../smartSelect/browser/bracket_selections.dart' show BracketSelectionRangeProvider;
import '../../smartSelect/browser/word_selections.dart' show WordSelectionRangeProvider;

class SelectionRanges {
  SelectionRanges(this.index, this.ranges);

  final int index;
  final List<Range> ranges;

  SelectionRanges mov(bool fwd) {
    final int index = this.index + (fwd ? 1 : -1);
    if (index < 0 || index >= ranges.length) {
      return this;
    }
    final SelectionRanges res = SelectionRanges(index, ranges);
    if (res.ranges[index].equalsRange(ranges[this.index])) {
      return res.mov(fwd);
    }
    return res;
  }
}

/// 1:1: `export class SmartSelectController implements IEditorContribution`.
class SmartSelectController {
  SmartSelectController(this._editor, this._languageFeaturesService);

  static const String ID = 'editor.contrib.smartSelectController';

  static SmartSelectController? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as SmartSelectController?;

  final Object _editor;
  final Object _languageFeaturesService;

  List<SelectionRanges>? _state;
  IDisposable? _selectionListener;
  bool _ignoreSelection = false;

  void dispose() {
    _selectionListener?.dispose();
  }

  Future<void> run(bool forward) async {
    if (!(_editor as dynamic).hasModel()) {
      return;
    }

    final List<Selection> selections =
        ((_editor as dynamic).getSelections() as List<dynamic>).cast<Selection>();
    final Object model = (_editor as dynamic).getModel() as Object;

    if (_state == null) {
      final Object registry =
          (_languageFeaturesService as dynamic).selectionRangeProvider as Object;
      final List<List<Range>> ranges = await provideSelectionRanges(
        registry as LanguageFeatureRegistry<Object>,
        model,
        selections.map((Selection s) => s.getPosition()).toList(),
        (_editor as dynamic).getOption(EditorOption.smartSelect) as SelectionRangesOptions,
        CancellationToken.none,
      );
      if (!arrays.isNonEmptyArray(ranges) || ranges.length != selections.length) {
        return;
      }
      if (!(_editor as dynamic).hasModel() ||
          !arrays.equals(
            ((_editor as dynamic).getSelections() as List<dynamic>).cast<Selection>(),
            selections,
            (Selection a, Selection b) => a.equalsSelection(b),
          )) {
        return;
      }

      for (int i = 0; i < ranges.length; i++) {
        ranges[i] = ranges[i].where((Range range) {
          return range.containsPosition(selections[i].getStartPosition()) &&
              range.containsPosition(selections[i].getEndPosition());
        }).toList();
        ranges[i].insert(0, selections[i]);
      }

      _state = ranges
          .map((List<Range> ranges) => SelectionRanges(0, ranges))
          .toList();

      _selectionListener?.dispose();
      _selectionListener = (_editor as dynamic).onDidChangeCursorPosition(() {
        if (!_ignoreSelection) {
          _selectionListener?.dispose();
          _state = null;
        }
      }) as IDisposable;
    }

    if (_state == null) {
      return;
    }
    _state = _state!
        .map((SelectionRanges state) => state.mov(forward))
        .toList();
    final List<Selection> newSelections = _state!.map((SelectionRanges state) {
      final Range range = state.ranges[state.index];
      return Selection.fromPositions(
          range.getStartPosition(), end: range.getEndPosition());
    }).toList();
    _ignoreSelection = true;
    try {
      (_editor as dynamic).setSelections(newSelections);
    } finally {
      _ignoreSelection = false;
    }
  }
}

/// 1:1: `abstract class AbstractSmartSelect extends EditorAction`.
abstract class AbstractSmartSelect extends EditorAction {
  AbstractSmartSelect(bool forward, IActionOptions opts) : super(opts) {
    _forward = forward;
  }

  late final bool _forward;

  @override
  Object? run(ServicesAccessor accessor, Object editor, Object? args) async {
    final SmartSelectController? controller = SmartSelectController.get(editor);
    if (controller != null) {
      await controller.run(_forward);
    }
    return null;
  }
}

/// 1:1 keybinding/menu options carriers (erased TS interfaces).
class IKeybindingsOptions {
  IKeybindingsOptions({this.kbExpr, this.primary, this.mac, this.secondary, this.weight});
  final Object? kbExpr;
  final Object? primary;
  final Object? mac;
  final Object? secondary;
  final Object? weight;
}

class IMenuOptions {
  IMenuOptions({required this.menuId, required this.group, required this.title, required this.order});
  final Object menuId;
  final String group;
  final Object title;
  final int order;
}

class GrowSelectionAction extends AbstractSmartSelect {
  GrowSelectionAction()
      : super(true, IActionOptions(
          id: 'editor.action.smartSelect.expand',
          precondition: null,
          label: localize2('smartSelect.expand', 'Expand Selection'),
          kbOpts: IKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.Shift | KeyMod.Alt | KeyCode.RightArrow,
            mac: IKeybindingsOptions(
              primary: KeyMod.CtrlCmd | KeyMod.WinCtrl | KeyMod.Shift | KeyCode.RightArrow,
              secondary: <Object>[
                KeyMod.WinCtrl | KeyMod.Shift | KeyCode.RightArrow,
              ],
            ),
            weight: KeybindingWeight.EditorContrib,
          ),
          menuOpts: IMenuOptions(
            menuId: MenuId.MenubarSelectionMenu,
            group: '1_basic',
            title: localize(
              <String, Object>{
                'key': 'miSmartSelectGrow',
                'comment': <String>['&& denotes a mnemonic'],
              },
              '&&Expand Selection',
            ),
            order: 2,
          ),
        ));
}

class ShrinkSelectionAction extends AbstractSmartSelect {
  ShrinkSelectionAction()
      : super(false, IActionOptions(
          id: 'editor.action.smartSelect.shrink',
          precondition: null,
          label: localize2('smartSelect.shrink', 'Shrink Selection'),
          kbOpts: IKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.Shift | KeyMod.Alt | KeyCode.LeftArrow,
            mac: IKeybindingsOptions(
              primary: KeyMod.CtrlCmd | KeyMod.WinCtrl | KeyMod.Shift | KeyCode.LeftArrow,
              secondary: <Object>[
                KeyMod.WinCtrl | KeyMod.Shift | KeyCode.LeftArrow,
              ],
            ),
            weight: KeybindingWeight.EditorContrib,
          ),
          menuOpts: IMenuOptions(
            menuId: MenuId.MenubarSelectionMenu,
            group: '1_basic',
            title: localize(
              <String, Object>{
                'key': 'miSmartSelectShrink',
                'comment': <String>['&& denotes a mnemonic'],
              },
              '&&Shrink Selection',
            ),
            order: 3,
          ),
        ));
}

/// 1:1: `export interface SelectionRangesOptions` (erased carrier).
class SelectionRangesOptions {
  SelectionRangesOptions({
    required this.selectLeadingAndTrailingWhitespace,
    required this.selectSubwords,
  });

  final bool selectLeadingAndTrailingWhitespace;
  final bool selectSubwords;
}

/// 1:1: `export async function provideSelectionRanges`.
Future<List<List<Range>>> provideSelectionRanges(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  List<Position> positions,
  SelectionRangesOptions options,
  CancellationToken token,
) async {
  final List<Object> providers = registry.all(null).toList()
    ..add(WordSelectionRangeProvider(options.selectSubwords));

  if (providers.length == 1) {
    providers.insert(0, BracketSelectionRangeProvider());
  }

  final List<Future<void>> work = <Future<void>>[];
  final List<List<Range>> allRawRanges = <List<Range>>[];

  for (final Object provider in providers) {
    work.add(Future.sync(() async {
      // TS always passes the token; the Dart provider ports omit it.
      Object? result;
      try {
        result = await (provider as dynamic)
            .provideSelectionRanges(model, positions, token);
      } on NoSuchMethodError {
        result = await (provider as dynamic)
            .provideSelectionRanges(model, positions);
      }
      if (arrays.isNonEmptyArray(result) && (result as List).length == positions.length) {
        for (int i = 0; i < positions.length; i++) {
          if (allRawRanges.length <= i) {
            allRawRanges.addAll(List<List<Range>>.filled(i + 1 - allRawRanges.length, <Range>[]));
          }
          // ignore: unnecessary_cast
          final List<dynamic> castResult = result as List<dynamic>;
          final List<dynamic> oneProviderRanges = castResult[i];
          for (final Object? oneProviderRange in oneProviderRanges) {
            final Object? rawRange = (oneProviderRange as dynamic).range;
            if (Range.isIRange(rawRange) &&
                Range.containsPositionStatic(rawRange as Range, positions[i])) {
              allRawRanges[i].add(Range.lift(rawRange)!);
            }
          }
        }
      }
    }).catchError((Object _) {}));
  }

  await Future.wait(work);

  return allRawRanges.map((List<Range> oneRawRanges) {
    if (oneRawRanges.isEmpty) {
      return <Range>[];
    }

    oneRawRanges.sort((Range a, Range b) {
      if (Position.isBeforeStatic(a.getStartPosition(), b.getStartPosition())) {
        return 1;
      } else if (Position.isBeforeStatic(b.getStartPosition(), a.getStartPosition())) {
        return -1;
      } else if (Position.isBeforeStatic(a.getEndPosition(), b.getEndPosition())) {
        return -1;
      } else if (Position.isBeforeStatic(b.getEndPosition(), a.getEndPosition())) {
        return 1;
      }
      return 0;
    });

    final List<Range> oneRanges = <Range>[];
    Range? last;
    for (final Range range in oneRawRanges) {
      if (last == null ||
          (range.containsRange(last) && !range.equalsRange(last))) {
        oneRanges.add(range);
        last = range;
      }
    }

    if (!options.selectLeadingAndTrailingWhitespace) {
      return oneRanges;
    }

    final List<Range> oneRangesWithTrivia = <Range>[oneRanges[0]];
    for (int i = 1; i < oneRanges.length; i++) {
      final Range prev = oneRanges[i - 1];
      final Range cur = oneRanges[i];
      if (cur.startLineNumber != prev.startLineNumber ||
          cur.endLineNumber != prev.endLineNumber) {
        final Range rangeNoWhitespace = Range(
          prev.startLineNumber,
          (model as dynamic).getLineFirstNonWhitespaceColumn(prev.startLineNumber) as int,
          prev.endLineNumber,
          (model as dynamic).getLineLastNonWhitespaceColumn(prev.endLineNumber) as int,
        );
        if (rangeNoWhitespace.containsRange(prev) &&
            !rangeNoWhitespace.equalsRange(prev) &&
            cur.containsRange(rangeNoWhitespace) &&
            !cur.equalsRange(rangeNoWhitespace)) {
          oneRangesWithTrivia.add(rangeNoWhitespace);
        }
        final Range rangeFull = Range(
          prev.startLineNumber,
          1,
          prev.endLineNumber,
          (model as dynamic).getLineMaxColumn(prev.endLineNumber) as int,
        );
        if (rangeFull.containsRange(prev) &&
            !rangeFull.equalsRange(rangeNoWhitespace) &&
            cur.containsRange(rangeFull) &&
            !cur.equalsRange(rangeFull)) {
          oneRangesWithTrivia.add(rangeFull);
        }
      }
      oneRangesWithTrivia.add(cur);
    }
    return oneRangesWithTrivia;
  }).toList();
}

void registerSmartSelect() {
  CommandsRegistry.registerCommandAlias(
      'editor.action.smartSelect.grow', 'editor.action.smartSelect.expand');
  registerEditorContribution(
      SmartSelectController.ID, SmartSelectController, EditorContributionInstantiation.Lazy);
  registerEditorAction(() => GrowSelectionAction());
  registerEditorAction(() => ShrinkSelectionAction());
}
