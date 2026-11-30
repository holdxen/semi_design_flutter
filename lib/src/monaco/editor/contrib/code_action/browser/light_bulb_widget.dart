// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/codeAction/browser/lightBulbWidget.ts @bfbf12b (501 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor`, `ITextModel`, `IKeybindingService` and DOM nodes are
//     dynamic carriers supplied by the host; DOM operations go through the
//     injectable [LightBulbWidgetEnvironment].
//   - TS module-load icon registrations become the idempotent, lazy
//     [registerLightBulbWidgetIcons]; its snapshot is exposed for truth replay.
//   - `LightBulbState` / `LightBulbInfo` / decoration options are carried by
//     plain Dart classes/maps so the state flow can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom;
import '../../../../base/browser/touch.dart' show Gesture;
import '../../../../base/common/codicons.dart' show Codicon;
import '../../../../base/common/event.dart'
    show Emitter, Event, eventRunAndSubscribe;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/observable.dart'
    show IObservable, IReader, ISettableObservable, autorun, derived, observableValue;
import '../../../../base/common/themables.dart' show ThemeIcon;
import '../../../../nls.dart' show localize;
import '../../../../platform/theme/common/icon_registry.dart' show registerIcon;
import '../../../browser/editor_browser.dart' show ContentWidgetPositionPreference;
import '../../../common/config/editor_options.dart'
    show EditorOption, ShowLightbulbIconMode;
import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart'
    show GlyphMarginLane, TrackedRangeStickiness;
import '../../../common/model/utils.dart' show computeIndentLevel;
import '../../codeAction/browser/code_action.dart' show autoFixCommandId, quickFixCommandId;

/// Page position of a DOM node (TS `dom.getDomNodePagePosition`).
class LightBulbPagePosition {
  const LightBulbPagePosition(this.top, this.height);

  final num top;
  final num height;
}

/// Injectable environment for the DOM operations of the widget.
class LightBulbWidgetEnvironment {
  LightBulbWidgetEnvironment({
    required this.createDomNode,
    required this.ignoreGestureTarget,
    required this.addGenericMouseDownListener,
    required this.addDomListener,
    required this.getDomNodePagePosition,
  });

  factory LightBulbWidgetEnvironment.defaultEnvironment() =>
      LightBulbWidgetEnvironment(
        createDomNode: (String description) => dom.$(description),
        ignoreGestureTarget: (Object node) => Gesture.ignoreTarget(node as dom.DomNode),
        addGenericMouseDownListener: (Object node, void Function(Object e) handler) =>
            dom.addStandardDisposableGenericMouseDownListener(
                node as dom.DomNode, handler),
        addDomListener: (Object node, String type, void Function(Object e) handler) =>
            dom.addDisposableListener(
                node as dom.DomNode, type, (dom.DomEvent e) => handler(e)),
        getDomNodePagePosition: (Object node) {
          final dom.IDomNodePagePosition p =
              dom.getDomNodePagePosition(node as dom.DomElement);
          return LightBulbPagePosition(p.top, p.height);
        },
      );

  final Object Function(String description) createDomNode;
  final IDisposable Function(Object node) ignoreGestureTarget;
  final IDisposable Function(Object node, void Function(Object e) handler)
      addGenericMouseDownListener;
  final IDisposable Function(
      Object node, String type, void Function(Object e) handler) addDomListener;
  final LightBulbPagePosition Function(Object node) getDomNodePagePosition;
}

/// 1:1: `export interface LightBulbInfo`.
class LightBulbInfo {
  LightBulbInfo({
    required this.actions,
    required this.trigger,
    required this.icon,
    required this.autoRun,
    required this.title,
    required this.isGutter,
  });

  final Object actions;
  final Object trigger;
  final ThemeIcon icon;
  final bool autoRun;
  final String title;
  final bool isGutter;
}

/// 1:1: `IPosition` carrier used for `widgetPosition.position`.
class LightBulbPosition {
  const LightBulbPosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;
}

/// 1:1: `IContentWidgetPosition` carrier.
class LightBulbWidgetPositionData {
  const LightBulbWidgetPositionData(this.position, this.preference);

  final LightBulbPosition position;
  final List<int> preference;
}

/// 1:1: `namespace LightBulbState` (`const enum Type`, `Hidden`, `Showing`).
abstract class LightBulbStateType {
  static const int hidden = 0;
  static const int showing = 1;
}

abstract class LightBulbState {
  int get type;
}

class LightBulbHidden implements LightBulbState {
  static const LightBulbHidden instance = LightBulbHidden();

  const LightBulbHidden();

  @override
  int get type => LightBulbStateType.hidden;
}

class LightBulbShowing implements LightBulbState {
  LightBulbShowing(
    this.actions,
    this.trigger,
    this.editorPosition,
    this.widgetPosition,
  );

  final Object actions;
  final Object trigger;
  final dynamic editorPosition;
  final dynamic widgetPosition;

  @override
  int get type => LightBulbStateType.showing;
}

// TS module-load registrations, made lazy (idempotent) in Dart.
bool _iconsRegistered = false;
late final ThemeIcon _gutterLightbulbIcon;
late final ThemeIcon _gutterLightbulbAutoFixIcon;
late final ThemeIcon _gutterLightbulbAIFixIcon;
late final ThemeIcon _gutterLightbulbAIFixAutoFixIcon;
late final ThemeIcon _gutterSparkleFilledIcon;

/// 1:1: the five `registerIcon(...)` module-load calls.
///
/// Returns a snapshot of `[id, description]` registrations.
List<List<Object?>> registerLightBulbWidgetIcons() {
  if (!_iconsRegistered) {
    _gutterLightbulbIcon = registerIcon(
      'gutter-lightbulb',
      Codicon['lightBulb']!,
      localize('gutterLightbulbWidget',
          'Icon which spawns code actions menu from the gutter when there is no space in the editor.'),
    );
    _gutterLightbulbAutoFixIcon = registerIcon(
      'gutter-lightbulb-auto-fix',
      Codicon['lightbulbAutofix']!,
      localize('gutterLightbulbAutoFixWidget',
          'Icon which spawns code actions menu from the gutter when there is no space in the editor and a quick fix is available.'),
    );
    _gutterLightbulbAIFixIcon = registerIcon(
      'gutter-lightbulb-sparkle',
      Codicon['lightbulbSparkle']!,
      localize('gutterLightbulbAIFixWidget',
          'Icon which spawns code actions menu from the gutter when there is no space in the editor and an AI fix is available.'),
    );
    _gutterLightbulbAIFixAutoFixIcon = registerIcon(
      'gutter-lightbulb-aifix-auto-fix',
      Codicon['lightbulbSparkleAutofix']!,
      localize('gutterLightbulbAIFixAutoFixWidget',
          'Icon which spawns code actions menu from the gutter when there is no space in the editor and an AI fix and a quick fix is available.'),
    );
    _gutterSparkleFilledIcon = registerIcon(
      'gutter-lightbulb-sparkle-filled',
      Codicon['sparkleFilled']!,
      localize('gutterLightbulbSparkleFilledWidget',
          'Icon which spawns code actions menu from the gutter when there is no space in the editor and an AI fix and a quick fix is available.'),
    );
    _iconsRegistered = true;
  }
  return <List<Object?>>[
    <Object?>['gutter-lightbulb', localize('gutterLightbulbWidget', 'Icon which spawns code actions menu from the gutter when there is no space in the editor.')],
    <Object?>['gutter-lightbulb-auto-fix', localize('gutterLightbulbAutoFixWidget', 'Icon which spawns code actions menu from the gutter when there is no space in the editor and a quick fix is available.')],
    <Object?>['gutter-lightbulb-sparkle', localize('gutterLightbulbAIFixWidget', 'Icon which spawns code actions menu from the gutter when there is no space in the editor and an AI fix is available.')],
    <Object?>['gutter-lightbulb-aifix-auto-fix', localize('gutterLightbulbAIFixAutoFixWidget', 'Icon which spawns code actions menu from the gutter when there is no space in the editor and an AI fix and a quick fix is available.')],
    <Object?>['gutter-lightbulb-sparkle-filled', localize('gutterLightbulbSparkleFilledWidget', 'Icon which spawns code actions menu from the gutter when there is no space in the editor and an AI fix and a quick fix is available.')],
  ];
}

/// 1:1: `export function computeLightBulbInfo(...)`.
LightBulbInfo? computeLightBulbInfo(
  Object actions,
  Object trigger,
  String? preferredKbLabel,
  String? quickFixKbLabel, [
  bool forGutter = false,
]) {
  final dynamic a = actions;
  final List<dynamic> validActions = a.validActions as List<dynamic>;
  if (validActions.length <= 0) {
    return null;
  }

  late ThemeIcon icon;
  bool autoRun = false;
  if (a.allAIFixes == true) {
    icon = forGutter ? _gutterSparkleFilledIcon : Codicon['sparkleFilled']!;
    if (validActions.length == 1) {
      autoRun = true;
    }
  } else if (a.hasAutoFix == true) {
    if (a.hasAIFix == true) {
      icon = forGutter
          ? _gutterLightbulbAIFixAutoFixIcon
          : Codicon['lightbulbSparkleAutofix']!;
    } else {
      icon = forGutter
          ? _gutterLightbulbAutoFixIcon
          : Codicon['lightbulbAutofix']!;
    }
  } else if (a.hasAIFix == true) {
    icon = forGutter
        ? _gutterLightbulbAIFixIcon
        : Codicon['lightbulbSparkle']!;
  } else {
    icon = forGutter ? _gutterLightbulbIcon : Codicon['lightBulb']!;
  }

  late String title;
  if (autoRun) {
    title = localize('codeActionAutoRun', 'Run: {0}', <Object?>[
      (validActions[0] as dynamic).action.title,
    ]);
  } else if (a.hasAutoFix == true && preferredKbLabel != null) {
    title = localize('preferredcodeActionWithKb',
        'Show Code Actions. Preferred Quick Fix Available ({0})',
        <Object?>[preferredKbLabel]);
  } else if (a.hasAutoFix != true && quickFixKbLabel != null) {
    title = localize('codeActionWithKb', 'Show Code Actions ({0})',
        <Object?>[quickFixKbLabel]);
  } else {
    title = localize('codeAction', 'Show Code Actions');
  }

  return LightBulbInfo(
    actions: actions,
    trigger: trigger,
    icon: icon,
    autoRun: autoRun,
    title: title,
    isGutter: forGutter,
  );
}

/// 1:1: `export class LightBulbWidget extends Disposable implements IContentWidget`.
class LightBulbWidget extends Disposable {
  LightBulbWidget(
    this._editor,
    this._keybindingService, [
    LightBulbWidgetEnvironment? environment,
  ])   : _env = environment ?? LightBulbWidgetEnvironment.defaultEnvironment() {
    registerLightBulbWidgetIcons();

    _lightbulbClasses = <String>[
      'codicon-' + _gutterLightbulbIcon.id,
      'codicon-' + _gutterLightbulbAIFixAutoFixIcon.id,
      'codicon-' + _gutterLightbulbAutoFixIcon.id,
      'codicon-' + _gutterLightbulbAIFixIcon.id,
      'codicon-' + _gutterSparkleFilledIcon.id,
    ];
    _preferredKbLabel = observableValue<String?, Object?>(this, null);
    _quickFixKbLabel = observableValue<String?, Object?>(this, null);
    _combinedInfo = derived<LightBulbInfo?, Object?>(this, (IReader reader) {
      final LightBulbState gutterState = _gutterState.read(reader);
      if (gutterState.type == LightBulbStateType.showing) {
        return _computeLightBulbInfo(gutterState, true,
            _preferredKbLabel.read(reader), _quickFixKbLabel.read(reader));
      }
      final LightBulbState state = _state.read(reader);
      if (state.type == LightBulbStateType.showing) {
        return _computeLightBulbInfo(state, false,
            _preferredKbLabel.read(reader), _quickFixKbLabel.read(reader));
      }
      return null;
    });
    lightBulbInfo = _combinedInfo;

    _domNode = _env.createDomNode('div.lightBulbWidget');
    (_domNode as dynamic).role = 'listbox';
    register(_env.ignoreGestureTarget(_domNode));

    (_editor as dynamic).addContentWidget(this);

    register((_editor as dynamic).onDidChangeModelContent((dynamic _) {
      // cancel when the line in question has been removed
      final dynamic editorModel = (_editor as dynamic).getModel();
      final LightBulbState state = _state.get();
      if (state.type != LightBulbStateType.showing ||
          editorModel == null ||
          (state as LightBulbShowing).editorPosition.lineNumber >=
              editorModel.getLineCount()) {
        hide();
      }

      final LightBulbState gutterState = _gutterState.get();
      if (gutterState.type != LightBulbStateType.showing ||
          editorModel == null ||
          (gutterState as LightBulbShowing).editorPosition.lineNumber >=
              editorModel.getLineCount()) {
        gutterHide();
      }
    }));

    register(_env.addGenericMouseDownListener(_domNode, (dynamic e) {
      final LightBulbState state = _state.get();
      if (state.type != LightBulbStateType.showing) {
        return;
      }
      final LightBulbShowing showing = state as LightBulbShowing;

      // Make sure that focus / cursor location is not lost when clicking widget icon
      (_editor as dynamic).focus();
      e.preventDefault();

      // a bit of extra work to make sure the menu
      // doesn't cover the line-text
      final LightBulbPagePosition position = _env.getDomNodePagePosition(_domNode);
      final num lineHeight =
          (_editor as dynamic).getOption(EditorOption.lineHeight) as num;

      num pad = (lineHeight / 3).floor();
      final dynamic widgetPosition = showing.widgetPosition;
      if (widgetPosition.position != null &&
          widgetPosition.position.lineNumber < showing.editorPosition.lineNumber) {
        pad += lineHeight;
      }

      _onClick.fire(<Object?>[
        e.posx,
        position.top + position.height + pad,
        showing.actions,
        showing.trigger,
      ] as Object?);
    }));

    register(_env.addDomListener(_domNode, 'mouseenter', (dynamic e) {
      if ((e.buttons & 1) != 1) {
        return;
      }
      // mouse enters lightbulb while the primary/left button
      // is being pressed -> hide the lightbulb
      hide();
    }));

    final Event<Object?> keybindingsEvent =
        (_keybindingService as dynamic).onDidUpdateKeybindings as Event<Object?>;
    register(eventRunAndSubscribe<Object?>(keybindingsEvent, (Object? _) {
      _preferredKbLabel.set(_keybindingLabel(autoFixCommandId), null, null);
      _quickFixKbLabel.set(_keybindingLabel(quickFixCommandId), null, null);
    }));

    // Autorun to update the DOM based on state changes
    register(autorun((IReader reader) {
      final LightBulbInfo? info = _combinedInfo.read(reader);
      _updateLightBulbTitleAndIcon(info);
      _updateGutterDecorationOptions(info);
    }));

    register((_editor as dynamic).onMouseDown((dynamic e) {
      final dynamic target = e.target;
      final dynamic element = target.element;
      if (element == null ||
          !_lightbulbClasses.any((String cls) =>
              element != null && element.classList.contains(cls) as bool)) {
        return;
      }

      final LightBulbState gutterState = _gutterState.get();
      if (gutterState.type != LightBulbStateType.showing) {
        return;
      }
      final LightBulbShowing showing = gutterState as LightBulbShowing;

      // Make sure that focus / cursor location is not lost when clicking widget icon
      (_editor as dynamic).focus();

      // a bit of extra work to make sure the menu
      // doesn't cover the line-text
      final LightBulbPagePosition position = _env.getDomNodePagePosition(element as Object);
      final num lineHeight =
          (_editor as dynamic).getOption(EditorOption.lineHeight) as num;

      num pad = (lineHeight / 3).floor();
      final dynamic widgetPosition = showing.widgetPosition;
      if (widgetPosition.position != null &&
          widgetPosition.position.lineNumber < showing.editorPosition.lineNumber) {
        pad += lineHeight;
      }

      _onClick.fire(<Object?>[
        e.event.posx,
        position.top + position.height + pad,
        showing.actions,
        showing.trigger,
      ] as Object?);
    }));
  }

  final Object _editor;
  final Object _keybindingService;
  final LightBulbWidgetEnvironment _env;

  String? _gutterDecorationID;

  /// 1:1: `onlyWithEmptySelection = false`.
  bool onlyWithEmptySelection = false;

  /// 1:1: `ModelDecorationOptions.register({...})` for `GUTTER_DECORATION`.
  static Map<String, Object?> gutterDecorationOptions() => <String, Object?>{
        'description': 'codicon-gutter-lightbulb-decoration',
        'glyphMarginClassName': ThemeIcon.asClassName(Codicon['lightBulb']!),
        'glyphMargin': <String, Object?>{'position': GlyphMarginLane.Left},
        'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
      };

  /// 1:1: `public static readonly ID`.
  static const String id = 'editor.contrib.lightbulbWidget';

  /// 1:1: `private static readonly _posPref`.
  static const List<int> positionPreference = <int>[
    ContentWidgetPositionPreference.EXACT,
  ];

  late final Object _domNode;

  final Emitter<Object?> _onClick = Emitter<Object?>();

  /// 1:1: `public readonly onClick`.
  Event<Object?> get onClick => _onClick.event;

  final ISettableObservable<LightBulbState, Object?> _state =
      observableValue<LightBulbState, Object?>(
          LightBulbHidden.instance, LightBulbHidden.instance);
  final ISettableObservable<LightBulbState, Object?> _gutterState =
      observableValue<LightBulbState, Object?>(
          LightBulbHidden.instance, LightBulbHidden.instance);

  late final IObservable<LightBulbInfo?> _combinedInfo;

  /// 1:1: `public readonly lightBulbInfo`.
  late final IObservable<LightBulbInfo?> lightBulbInfo;

  List<String> _iconClasses = <String>[];

  late final List<String> _lightbulbClasses;

  late final ISettableObservable<String?, Object?> _preferredKbLabel;
  late final ISettableObservable<String?, Object?> _quickFixKbLabel;

  Map<String, Object?> gutterDecoration = gutterDecorationOptions();

  String? _keybindingLabel(String commandId) {
    final dynamic service = _keybindingService;
    final dynamic kb = service.lookupKeybinding(commandId);
    return kb == null ? null : kb.getLabel() as String?;
  }

  /// 1:1: `private static _computeLightBulbInfo(...)`.
  static LightBulbInfo? _computeLightBulbInfo(
    LightBulbState state,
    bool forGutter,
    String? preferredKbLabel,
    String? quickFixKbLabel,
  ) {
    if (state.type != LightBulbStateType.showing) {
      return null;
    }
    final LightBulbShowing showing = state as LightBulbShowing;
    return computeLightBulbInfo(
      showing.actions,
      showing.trigger,
      preferredKbLabel,
      quickFixKbLabel,
      forGutter,
    );
  }

  @override
  void dispose() {
    super.dispose();
    (_editor as dynamic).removeContentWidget(this);
    if (_gutterDecorationID != null) {
      _removeGutterDecoration(_gutterDecorationID!);
    }
  }

  /// 1:1: `getId()`.
  String getId() => 'LightBulbWidget';

  /// 1:1: `getDomNode()`.
  Object getDomNode() => _domNode;

  /// 1:1: `getPosition()`.
  Object? getPosition() {
    final LightBulbState state = _state.get();
    return state.type == LightBulbStateType.showing
        ? (state as LightBulbShowing).widgetPosition
        : null;
  }

  /// 1:1: `public update(actions, trigger, atPosition)`.
  void update(Object actions, Object trigger, Object atPosition) {
    final dynamic a = actions;
    final dynamic editor = _editor;
    if ((a.validActions as List).length <= 0) {
      gutterHide();
      return hide();
    }

    if (onlyWithEmptySelection) {
      final dynamic selection = editor.getSelection();
      if (selection == null || selection.isEmpty() != true) {
        gutterHide();
        return hide();
      }
    }

    final bool hasTextFocus = editor.hasTextFocus() as bool;
    if (!hasTextFocus) {
      gutterHide();
      return hide();
    }

    final dynamic options = editor.getOptions();
    final dynamic lightbulbOption = options.get(EditorOption.lightbulb);
    if (lightbulbOption.enabled == ShowLightbulbIconMode.Off) {
      gutterHide();
      return hide();
    }

    final dynamic model = editor.getModel();
    if (model == null) {
      gutterHide();
      return hide();
    }

    final dynamic validated = model.validatePosition(atPosition);
    final int lineNumber = validated.lineNumber as int;
    final int column = validated.column as int;

    final int tabSize = model.getOptions().tabSize as int;
    final dynamic fontInfo = options.get(EditorOption.fontInfo);
    final String lineContent = model.getLineContent(lineNumber) as String;
    final int indent = computeIndentLevel(lineContent, tabSize);
    final bool lineHasSpace = fontInfo.spaceWidth * indent > 22;
    bool isFolded(int line) =>
        line > 2 &&
        editor.getTopForLineNumber(line) == editor.getTopForLineNumber(line - 1);

    // Check for glyph margin decorations of any kind
    final dynamic currLineDecorations = editor.getLineDecorations(lineNumber);
    bool hasDecoration = false;
    if (currLineDecorations != null) {
      for (final dynamic decoration in currLineDecorations as Iterable<dynamic>) {
        final Object? glyphClass = decoration.options.glyphMarginClassName;
        if (glyphClass != null &&
            !_lightbulbClasses.any((String className) =>
                (glyphClass as String).contains(className))) {
          hasDecoration = true;
          break;
        }
      }
    }

    int effectiveLineNumber = lineNumber;
    int effectiveColumnNumber = 1;
    if (!lineHasSpace) {
      // Checks if line is empty or starts with any amount of whitespace
      bool isLineEmptyOrIndented(int line) {
        final String content = model.getLineContent(line) as String;
        return RegExp(r'^\s*$|^\s+').hasMatch(content) ||
            content.length <= effectiveColumnNumber;
      }

      if (lineNumber > 1 && !isFolded(lineNumber - 1)) {
        final int lineCount = model.getLineCount() as int;
        final bool endLine = lineNumber == lineCount;
        final bool prevLineEmptyOrIndented =
            lineNumber > 1 && isLineEmptyOrIndented(lineNumber - 1);
        final bool nextLineEmptyOrIndented =
            !endLine && isLineEmptyOrIndented(lineNumber + 1);
        final bool currLineEmptyOrIndented = isLineEmptyOrIndented(lineNumber);
        final bool notEmpty = !nextLineEmptyOrIndented && !prevLineEmptyOrIndented;

        // check above and below. if both are blocked, display lightbulb in the gutter.
        if (!nextLineEmptyOrIndented &&
            !prevLineEmptyOrIndented &&
            !hasDecoration) {
          _gutterState.set(
            LightBulbShowing(actions, trigger, atPosition, LightBulbWidgetPositionData(
              LightBulbPosition(effectiveLineNumber, effectiveColumnNumber),
              positionPreference,
            )),
            null,
            null,
          );
          renderGutterLightbub();
          return hide();
        } else if (prevLineEmptyOrIndented ||
            endLine ||
            (prevLineEmptyOrIndented && !currLineEmptyOrIndented)) {
          effectiveLineNumber -= 1;
        } else if (nextLineEmptyOrIndented ||
            (notEmpty && currLineEmptyOrIndented)) {
          effectiveLineNumber += 1;
        }
      } else if (lineNumber == 1 &&
          (lineNumber == model.getLineCount() ||
              !isLineEmptyOrIndented(lineNumber + 1) &&
                  !isLineEmptyOrIndented(lineNumber))) {
        // special checks for first line blocked vs. not blocked.
        _gutterState.set(
          LightBulbShowing(actions, trigger, atPosition, LightBulbWidgetPositionData(
              LightBulbPosition(effectiveLineNumber, effectiveColumnNumber),
              positionPreference,
            )),
          null,
          null,
        );

        if (hasDecoration) {
          gutterHide();
        } else {
          renderGutterLightbub();
          return hide();
        }
      } else if ((lineNumber < model.getLineCount()) &&
          !isFolded(lineNumber + 1)) {
        effectiveLineNumber += 1;
      } else if (column * fontInfo.spaceWidth < 22) {
        // cannot show lightbulb above/below and showing
        // it inline would overlay the cursor...
        return hide();
      }
      effectiveColumnNumber = RegExp(r'^\S\s*$')
              .hasMatch(model.getLineContent(effectiveLineNumber) as String)
          ? 2
          : 1;
    }

    _state.set(
      LightBulbShowing(actions, trigger, atPosition, LightBulbWidgetPositionData(
              LightBulbPosition(effectiveLineNumber, effectiveColumnNumber),
              positionPreference,
            )),
      null,
      null,
    );

    if (_gutterDecorationID != null) {
      _removeGutterDecoration(_gutterDecorationID!);
      gutterHide();
    }

    final List<dynamic> validActions = a.validActions as List<dynamic>;
    final Object? actionKind = validActions[0].action.kind;
    if (validActions.length != 1 || actionKind == null) {
      editor.layoutContentWidget(this);
      return;
    }

    editor.layoutContentWidget(this);
  }

  /// 1:1: `public hide()`.
  void hide() {
    if (identical(_state.get(), LightBulbHidden.instance)) {
      return;
    }

    _state.set(LightBulbHidden.instance, null, null);
    (_editor as dynamic).layoutContentWidget(this);
  }

  /// 1:1: `public gutterHide()`.
  void gutterHide() {
    if (identical(_gutterState.get(), LightBulbHidden.instance)) {
      return;
    }

    if (_gutterDecorationID != null) {
      _removeGutterDecoration(_gutterDecorationID!);
    }

    _gutterState.set(LightBulbHidden.instance, null, null);
  }

  void _updateLightBulbTitleAndIcon(LightBulbInfo? info) {
    final dynamic node = _domNode;
    for (final String cls in _iconClasses) {
      node.classList.remove(cls);
    }
    _iconClasses = <String>[];
    if (info == null || info.isGutter) {
      return;
    }
    node.title = info.title;
    _iconClasses = ThemeIcon.asClassNameArray(info.icon);
    for (final String cls in _iconClasses) {
      node.classList.add(cls);
    }
  }

  void _updateGutterDecorationOptions(LightBulbInfo? info) {
    if (info == null || !info.isGutter) {
      return;
    }

    gutterDecoration = <String, Object?>{
      'description': 'codicon-gutter-lightbulb-decoration',
      'glyphMarginClassName': ThemeIcon.asClassName(info.icon),
      'glyphMargin': <String, Object?>{'position': GlyphMarginLane.Left},
      'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    };
  }

  /// 1:1: `private renderGutterLightbub()`.
  void renderGutterLightbub() {
    final dynamic selection = (_editor as dynamic).getSelection();
    if (selection == null) {
      return;
    }

    if (_gutterDecorationID == null) {
      _addGutterDecoration(selection.startLineNumber as int);
    } else {
      _updateGutterDecoration(_gutterDecorationID!, selection.startLineNumber as int);
    }
  }

  void _addGutterDecoration(int lineNumber) {
    (_editor as dynamic).changeDecorations((dynamic accessor) {
      _gutterDecorationID = accessor.addDecoration(
        Range(lineNumber, 0, lineNumber, 0),
        gutterDecoration,
      ) as String?;
    });
  }

  void _removeGutterDecoration(String decorationId) {
    (_editor as dynamic).changeDecorations((dynamic accessor) {
      accessor.removeDecoration(decorationId);
      _gutterDecorationID = null;
    });
  }

  void _updateGutterDecoration(String decorationId, int lineNumber) {
    (_editor as dynamic).changeDecorations((dynamic accessor) {
      accessor.changeDecoration(decorationId, Range(lineNumber, 0, lineNumber, 0));
      accessor.changeDecorationOptions(decorationId, gutterDecoration);
    });
  }

  // Replay helpers (state is observable but private in TS).
  LightBulbState get currentState => _state.get();
  LightBulbState get currentGutterState => _gutterState.get();
  Object get domNode => _domNode;
  Map<String, Object?> get currentGutterDecoration => gutterDecoration;
  List<String> get iconClasses => List<String>.from(_iconClasses);
}
