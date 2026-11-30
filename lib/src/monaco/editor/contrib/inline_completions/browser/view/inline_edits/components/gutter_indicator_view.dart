// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/components/gutterIndicatorView.ts @bfbf12b (613 lines).
//   Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / hover / instantiation /
//     accessibility / theme / userInteraction services are dynamic handles
//     (same carrier approach as the other inlineEdits views).
//   * The `n` DOM builder (incl. `n.ref`, `renderIcon`, `withStyles`) is
//     abstracted behind [GutterIndicatorDom] (default noop) so the derived
//     layout logic stays headless and replayable.
//   * Web Animations `Animation#finished` is an injectable `animatePulse` hook;
//     reduced motion short-circuits via `isMotionReduced()`.
//   * `StickyScrollController.get(editor)` is a host hook returning the sticky
//     scroll height observable (or `null` when absent).
//   * `InlineEditTabAction` members are the port's String constants
//     (`Jump` / `Accept` / `Inactive`), matching `inlineEditsViewInterface.dart`.
//   * `derived(owner, reader => ...)` keeps the port's signature
//     `derived<T, TChange>(owner, fn)`; `debouncedObservable` is imported from
//     the observable facade, and `runOnChange` takes the port's 2 type args.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Event, Emitter;
import '../../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        ISettableObservable,
        ITransaction,
        autorun,
        debouncedObservable,
        derived,
        observableFromEvent,
        observableValue,
        constObservable,
        runOnChange;
import '../../../../../../../base/common/themables.dart' show ThemeIcon;
import '../../../../../../../platform/theme/common/color_utils.dart'
    show asCssVariable;
import '../../../../../../common/config/editor_options.dart'
    show EditorOption, RenderLineNumbersType;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../inlineCompletions/browser/model/inline_suggestion_item.dart' show InlineSuggestionItem;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart' show InlineEditTabAction;
import '../theme.dart'
    show
        INLINE_EDITS_BORDER_RADIUS,
        getEditorBlendedColor,
        inlineEditIndicatorBackground,
        inlineEditIndicatorPrimaryBackground,
        inlineEditIndicatorPrimaryBorder,
        inlineEditIndicatorPrimaryForeground,
        inlineEditIndicatorSecondaryBackground,
        inlineEditIndicatorSecondaryBorder,
        inlineEditIndicatorSecondaryForeground,
        inlineEditIndicatorSuccessfulBackground,
        inlineEditIndicatorSuccessfulBorder,
        inlineEditIndicatorSuccessfulForeground;
import '../utils/utils.dart' show mapOutFalsy, rectToProps, PathBuilder;

/// 1:1: `const CODICON_SIZE_PX = 16`.
const int codiconSizePx = 16;

/// 1:1: `const CODICON_PADDING_PX = 2`.
const int codiconPaddingPx = 2;

/// 1:1: the `'right' | 'top' | 'bottom'` union of `iconDirection`.
abstract final class GutterIndicatorIconDirection {
  static const String top = 'top';
  static const String bottom = 'bottom';
  static const String right = 'right';
}

/// 1:1: `GutterIndicatorCustomization`.
class GutterIndicatorCustomization {
  const GutterIndicatorCustomization({this.icon});

  /// 1:1: `readonly icon?: ThemeIcon`.
  final ThemeIcon? icon;
}

/// 1:1: `InlineEditsGutterIndicatorData`.
class InlineEditsGutterIndicatorData {
  const InlineEditsGutterIndicatorData(
    this.gutterMenuData,
    this.originalRange,
    this.model,
    this.altAction, [
    this.customization,
  ]);

  final InlineSuggestionGutterMenuData gutterMenuData;
  final LineRange originalRange;
  final SimpleInlineSuggestModel model;
  final Object? altAction;
  final GutterIndicatorCustomization? customization;
}

/// 1:1: `InlineSuggestionGutterMenuData`.
class InlineSuggestionGutterMenuData {
  const InlineSuggestionGutterMenuData(
    this.action,
    this.displayName,
    this.extensionCommands,
    this.alternativeAction,
    this.modelInfo,
    this.setModelId, {
    this.extensionCommandsOnly = false,
  });

  /// 1:1: `static fromInlineSuggestion(suggestion)`.
  ///
  /// `suggestion.action?.kind === 'edit' ? suggestion.action.alternativeAction
  /// : undefined` and `provider.displayName ?? localize(...)` are preserved.
  factory InlineSuggestionGutterMenuData.fromInlineSuggestion(
    InlineSuggestionItem suggestion, {
    String Function(String key, String defaultValue)? localize,
  }) {
    final dynamic action = (suggestion as dynamic).action;
    final Object? alternativeAction =
        action != null && (action as dynamic).kind == 'edit'
            ? (action as dynamic).alternativeAction
            : null;
    final dynamic source = (suggestion as dynamic).source;
    final dynamic commands = ((source as dynamic).inlineSuggestions
            as dynamic)
        ?.commands;
    final dynamic provider = (source as dynamic).provider;
    final String ilnDefault =
        localize?.call('inlineSuggestion', 'Inline Suggestion') ??
            'Inline Suggestion';
    final dynamic displayName = (provider as dynamic).displayName;
    return InlineSuggestionGutterMenuData(
      (suggestion as dynamic).gutterMenuLinkAction,
      displayName as String? ?? ilnDefault,
      commands != null && (commands as List<Object?>).isNotEmpty
          ? <List<Object?>>[commands as List<Object?>]
          : <List<Object?>>[],
      alternativeAction,
      (provider as dynamic).modelInfo,
      (provider as dynamic).setModelId == null
          ? null
          // 1:1: `provider.setModelId?.bind(provider)`.
          : (String modelId) async =>
              (provider as dynamic).setModelId(modelId) as Future<void>,
    );
  }

  final Object? action; // `Command | undefined`
  final String displayName;
  final List<List<Object?>> extensionCommands;
  final Object? alternativeAction;
  final Object? modelInfo;
  final Future<void> Function(String modelId)? setModelId;
  final bool extensionCommandsOnly;
}

/// 1:1: `SimpleInlineSuggestModel`.
class SimpleInlineSuggestModel {
  const SimpleInlineSuggestModel(this.accept, this.jump);

  /// 1:1: `static fromInlineCompletionModel(model)`.
  factory SimpleInlineSuggestModel.fromInlineCompletionModel(dynamic model) =>
      SimpleInlineSuggestModel(
        () => (model as dynamic).accept(),
        () => (model as dynamic).jump(),
      );

  final void Function() accept;
  final void Function() jump;
}

/// The `{ range, lineOffsetRange }` object literal returned by `_state`.
class GutterIndicatorState {
  const GutterIndicatorState(this.range, this.lineOffsetRange);

  /// 1:1: `range` is the observable carried by `mapOutFalsy` (an
  /// `IObservable<LineRange>`), not a plain `LineRange`.
  final IObservable<LineRange> range;
  final IObservable<OffsetRange> lineOffsetRange;
}

/// The object literal returned by `_layout` (all three branches).
class GutterIndicatorLayout {
  const GutterIndicatorLayout({
    required this.gutterEditArea,
    required this.icon,
    required this.iconDirection,
    required this.iconRect,
    required this.pillRect,
    required this.iconVisible,
    this.lineNumberRect,
  });

  final Rect gutterEditArea;
  final IObservable<Object?> icon;
  final String iconDirection;
  final Rect iconRect;
  final Rect pillRect;
  final bool iconVisible;
  final Rect? lineNumberRect;
}

/// `n.ref<T>()`: a holder the DOM builder fills with the real element.
class GutterIndicatorNodeRef {
  Object? element;
}

/// A buildable DOM node (or a `null` element for the noop builder).
class GutterIndicatorNode {
  const GutterIndicatorNode(this.element);

  final Object? element;

  GutterIndicatorNode keepUpdated(DisposableStore store) => this;

  void readEffect(IReader reader) {}
}

/// 1:1: the `n` DOM surface used by `_indicator`.
abstract class GutterIndicatorDom {
  const GutterIndicatorDom();

  GutterIndicatorNodeRef ref();

  GutterIndicatorNode div(
      Map<String, Object?> attrs, List<Object?> children);

  /// 1:1: `renderIcon(icon)`.
  Object? renderIcon(Object? icon);

  /// 1:1: `withStyles(element, styles)`.
  Object? withStyles(Object? element, Map<String, String> styles);

  static const GutterIndicatorDom noop = _NoopGutterIndicatorDom();
}

class _NoopGutterIndicatorDom extends GutterIndicatorDom {
  const _NoopGutterIndicatorDom();

  @override
  GutterIndicatorNodeRef ref() => GutterIndicatorNodeRef();

  @override
  GutterIndicatorNode div(Map<String, Object?> attrs, List<Object?> children) =>
      const GutterIndicatorNode(null);

  @override
  Object? renderIcon(Object? icon) => icon;

  @override
  Object? withStyles(Object? element, Map<String, String> styles) => element;
}

/// 1:1: the codicons referenced by `_layout` (`Codicon.*`).
abstract final class GutterIndicatorCodicons {
  static const Object keyboardTab = 'codicon.keyboardTab';
  static const Object arrowRight = 'codicon.arrowRight';
  static const Object check = 'codicon.check';
  static const Object keyboardTabAbove = 'codicon.keyboardTabAbove';
  static const Object keyboardTabBelow = 'codicon.keyboardTabBelow';
}

/// 1:1: `InlineEditsGutterIndicator extends Disposable`.
class InlineEditsGutterIndicator extends Disposable {
  InlineEditsGutterIndicator(
    this._editorObs,
    this._data,
    this._tabAction,
    this._verticalOffset,
    this._isHoveringOverInlineEdit,
    this._focusIsInMenu, {
    dynamic hoverService,
    dynamic instantiationService,
    dynamic accessibilityService,
    dynamic themeService,
    dynamic userInteractionService,
    GutterIndicatorDom? dom,
    IObservable<num>? Function(dynamic editor)? stickyScrollHeightFactory,
    Future<void> Function(
            Object? element, List<Map<String, Object?>> keyframes)?
        animatePulse,
    dynamic Function(Object? target, Object? content)? showInstantHover,
    dynamic Function(Object? element, DisposableStore store)?
        createFocusTracker,
    void Function(Object? element)? applyFontInfo,
  })  : _hoverService = hoverService,
        _instantiationService = instantiationService,
        _accessibilityService = accessibilityService,
        _themeService = themeService,
        _userInteractionService = userInteractionService,
        _dom = dom ?? GutterIndicatorDom.noop,
        _stickyScrollHeightFactory = stickyScrollHeightFactory,
        _animatePulse = animatePulse,
        _showInstantHover = showInstantHover,
        _createFocusTracker = createFocusTracker,
        _applyFontInfo = applyFontInfo {
    _originalRangeObs = mapOutFalsy(_data.map(
        (InlineEditsGutterIndicatorData? d, IReader _) =>
            d?.originalRange));

    // 1:1: `StickyScrollController.get(this._editorObs.editor)`; when absent the
    // source falls back to `constObservable(0)`.
    final IObservable<num>? sticky = _stickyScrollHeightFactory != null
        ? _stickyScrollHeightFactory((_editorObs as dynamic).editor)
        : null;
    _stickyScrollHeight = sticky ?? constObservable<num>(0);

    _isHoveredOverInlineEditDebounced =
        debouncedObservable(_isHoveringOverInlineEdit, 100);

    final GutterIndicatorNode indicator = _indicator.keepUpdated(disposableStore);

    final IDisposable? overlay = ((_editorObs as dynamic).createOverlayWidget(
      <String, Object?>{
        'domNode': indicator.element,
        'position': constObservable<Object?>(null),
        'allowEditorOverflow': false,
        'minContentWidthInPx': constObservable<num>(0),
      },
    ) as IDisposable?);
    if (overlay != null) {
      register(overlay);
    }

    // 1:1: `this._register(this._editorObs.editor.onDidScrollChange(() => { this._isHoveredOverIcon.set(false, undefined); }))`
    register(((_editorObs as dynamic).editor as dynamic)
        .onDidScrollChange(() {
      _isHoveredOverIcon.set(false, null, null);
    }) as IDisposable);

    // pulse animation when hovering inline edit
    register(runOnChange<bool, void>(
        _isHoveredOverInlineEditDebounced, (bool isHovering, bool _, __) {
      if (isHovering) {
        triggerAnimation();
      }
    }));

    // 1:1: `autorun(reader => { indicator.readEffect(reader); if (indicator.element) this._editorObs.editor.applyFontInfo(indicator.element); })`
    register(autorun((IReader reader) {
      indicator.readEffect(reader);
      if (indicator.element != null) {
        // For the line number
        _applyFontInfo?.call(indicator.element);
      }
    }));
  }

  final dynamic _editorObs; // `ObservableCodeEditor`
  final IObservable<InlineEditsGutterIndicatorData?> _data;
  final IObservable<String> _tabAction;
  final IObservable<num> _verticalOffset;
  final IObservable<bool> _isHoveringOverInlineEdit;
  final ISettableObservable<bool, void> _focusIsInMenu;
  final dynamic _hoverService;
  final dynamic _instantiationService;
  final dynamic _accessibilityService;
  final dynamic _themeService;
  final dynamic _userInteractionService;
  final GutterIndicatorDom _dom;
  final IObservable<num>? Function(dynamic editor)? _stickyScrollHeightFactory;
  final Future<void> Function(Object? element, List<Map<String, Object?>> keyframes)?
      _animatePulse;
  final dynamic Function(Object? target, Object? content)? _showInstantHover;
  final dynamic Function(Object? element, DisposableStore store)?
      _createFocusTracker;
  final void Function(Object? element)? _applyFontInfo;

  late final IObservable<bool> _isHoveredOverInlineEditDebounced;

  /// 1:1: `private readonly _modifierPressed = derived(this, reader => this._userInteractionService.readModifierKeyStatus(...).shiftKey)`.
  late final IObservable<bool> _modifierPressed = derived<bool, void>(this,
      (IReader reader) {
    final dynamic status = (_userInteractionService as dynamic)
        .readModifierKeyStatus(
            ((_editorObs as dynamic).editor as dynamic).getDomNode(), reader);
    return (status as dynamic).shiftKey as bool;
  });

  /// 1:1: `private readonly _gutterIndicatorStyles`.
  late final IObservable<Map<String, String>> _gutterIndicatorStyles =
      derived<Map<String, String>, void>(this, (IReader reader) {
    String v = _tabAction.read(reader);

    // TODO: add source of truth for alt action active and key pressed
    final dynamic data = _data.read(reader);
    final dynamic altAction = data == null ? null : (data as dynamic).altAction;
    final bool modifiedPressed = _modifierPressed.read(reader);
    if (altAction != null && modifiedPressed) {
      v = InlineEditTabAction.Inactive;
    }

    if (v == InlineEditTabAction.Inactive) {
      return <String, String>{
        'background': getEditorBlendedColor(
                inlineEditIndicatorSecondaryBackground, _themeService)
            .read(reader),
        'foreground': getEditorBlendedColor(
                inlineEditIndicatorSecondaryForeground, _themeService)
            .read(reader),
        'border': getEditorBlendedColor(
                inlineEditIndicatorSecondaryBorder, _themeService)
            .read(reader),
      };
    }
    if (v == InlineEditTabAction.Jump) {
      return <String, String>{
        'background': getEditorBlendedColor(
                inlineEditIndicatorPrimaryBackground, _themeService)
            .read(reader),
        'foreground': getEditorBlendedColor(
                inlineEditIndicatorPrimaryForeground, _themeService)
            .read(reader),
        'border': getEditorBlendedColor(
                inlineEditIndicatorPrimaryBorder, _themeService)
            .read(reader),
      };
    }
    if (v == InlineEditTabAction.Accept) {
      return <String, String>{
        'background': getEditorBlendedColor(
                inlineEditIndicatorSuccessfulBackground, _themeService)
            .read(reader),
        'foreground': getEditorBlendedColor(
                inlineEditIndicatorSuccessfulForeground, _themeService)
            .read(reader),
        'border': getEditorBlendedColor(
                inlineEditIndicatorSuccessfulBorder, _themeService)
            .read(reader),
      };
    }
    // 1:1: `assertNever(v)`.
    throw StateError('Unexpected value: $v');
  });

  /// 1:1: `public triggerAnimation(): Promise<Animation>`.
  ///
  /// Returns the animation's `finished` handle; the reduced-motion branch is
  /// `new Animation(null, null).finished`, i.e. already completed.
  Future<Object?> triggerAnimation() {
    if ((_accessibilityService as dynamic).isMotionReduced() as bool) {
      return Future<Object?>.value(null);
    }

    // PULSE ANIMATION:
    final Future<void>? animation = _animatePulse?.call(
      _iconRef.element,
      <Map<String, Object?>>[
        <String, Object?>{
          'outline':
              '2px solid ${_gutterIndicatorStyles.get()['border']}',
          'outlineOffset': '-1px',
          'offset': 0,
        },
        <String, Object?>{
          'outline': '2px solid transparent',
          'outlineOffset': '10px',
          'offset': 1,
        },
      ],
    );
    return animation ?? Future<Object?>.value(null);
  }

  late final IObservable<Object?> _originalRangeObs;

  /// 1:1: `private readonly _state`.
  late final IObservable<GutterIndicatorState?> _state =
      derived<GutterIndicatorState?, void>(this, (IReader reader) {
    final Object? rangeObs = _originalRangeObs.read(reader);
    if (rangeObs is! IObservable<LineRange>) {
      return null;
    }
    return GutterIndicatorState(
      rangeObs,
      (_editorObs as dynamic).observeLineOffsetRange(rangeObs, (reader as dynamic).store)
          as IObservable<OffsetRange>,
    );
  });

  late final IObservable<num> _stickyScrollHeight;

  /// 1:1: `private readonly _lineNumberToRender`.
  late final IObservable<String> _lineNumberToRender =
      derived<String, void>(this, (IReader reader) {
    if (_verticalOffset.read(reader) != 0) {
      return '';
    }

    final dynamic data = _data.read(reader);
    final LineRange? originalRange =
        data == null ? null : (data as dynamic).originalRange as LineRange?;
    final int? lineNumber = originalRange?.startLineNumber;
    final dynamic lineNumberOptions = ((_editorObs as dynamic)
            .getOption(EditorOption.lineNumbers) as IObservable<Object?>)
        .read(reader);
    final int renderType = (lineNumberOptions as dynamic).renderType as int;

    if (lineNumber == null || renderType == RenderLineNumbersType.off) {
      return '';
    }

    if (renderType == RenderLineNumbersType.interval) {
      final dynamic cursorPosition = ((_editorObs as dynamic).cursorPosition
              as IObservable<Object?>)
          .read(reader);
      if (lineNumber % 10 == 0 ||
          (cursorPosition != null &&
              (cursorPosition as dynamic).lineNumber == lineNumber)) {
        return lineNumber.toString();
      }
      return '';
    }

    if (renderType == RenderLineNumbersType.relative) {
      final dynamic cursorPosition = ((_editorObs as dynamic).cursorPosition
              as IObservable<Object?>)
          .read(reader);
      if (cursorPosition == null) {
        return '';
      }
      final int relativeLineNumber =
          (lineNumber - ((cursorPosition as dynamic).lineNumber as int)).abs();
      if (relativeLineNumber == 0) {
        return lineNumber.toString();
      }
      return relativeLineNumber.toString();
    }

    if (renderType == RenderLineNumbersType.custom) {
      final dynamic renderFn = (lineNumberOptions as dynamic).renderFn;
      if (renderFn != null) {
        return (renderFn as Function)(lineNumber) as String;
      }
      return '';
    }

    return lineNumber.toString();
  });

  /// 1:1: `private readonly _availableWidthForIcon`.
  late final IObservable<num Function(num)> _availableWidthForIcon =
      derived<num Function(num), void>(this, (IReader reader) {
    final dynamic textModel = ((_editorObs as dynamic).editor as dynamic).getModel();
    final dynamic editor = (_editorObs as dynamic).editor;
    final dynamic layout = ((_editorObs as dynamic).layoutInfo
            as IObservable<Object?>)
        .read(reader);
    final num gutterWidth = ((layout as dynamic).decorationsLeft as num) +
        ((layout as dynamic).decorationsWidth as num) -
        ((layout as dynamic).glyphMarginLeft as num);

    if (textModel == null || gutterWidth <= 0) {
      return (num _) => 0;
    }

    // no glyph margin => the entire gutter width is available as there is no
    // optimal place to put the icon
    if ((layout as dynamic).lineNumbersLeft == 0) {
      return (num _) => gutterWidth;
    }

    final dynamic lineNumberOptions = ((_editorObs as dynamic)
            .getOption(EditorOption.lineNumbers) as IObservable<Object?>)
        .read(reader);
    final int renderType = (lineNumberOptions as dynamic).renderType as int;
    if (renderType == RenderLineNumbersType.relative || // likely to flicker
        renderType == RenderLineNumbersType.off) {
      return (num _) => gutterWidth;
    }

    final num w = ((editor as dynamic).getOption(EditorOption.fontInfo)
            as dynamic)
        .typicalHalfwidthCharacterWidth as num;
    final num rightOfLineNumber =
        ((layout as dynamic).lineNumbersLeft as num) +
            ((layout as dynamic).lineNumbersWidth as num);
    final int totalLines = (textModel as dynamic).getLineCount() as int;
    final int totalLinesDigits =
        (totalLines + 1 /* 0 based to 1 based*/).toString().length;

    final List<_OffsetDigits> offsetDigits = <_OffsetDigits>[];

    // We only need to pre compute the usable width left of the line number for
    // the first line number with a given digit count
    for (int digits = 1; digits <= totalLinesDigits; digits++) {
      final int firstLineNumberWithDigitCount = _pow10(digits - 1);
      final num topOfLineNumber = (editor as dynamic)
          .getTopForLineNumber(firstLineNumberWithDigitCount) as num;
      final num digitsWidth = digits * w;
      final num usableWidthLeftOfLineNumber = _minNum(
          gutterWidth,
          _maxNum(
              0,
              rightOfLineNumber -
                  digitsWidth -
                  ((layout as dynamic).glyphMarginLeft as num)));
      offsetDigits.add(_OffsetDigits(firstLineNumberWithDigitCount,
          topOfLineNumber, usableWidthLeftOfLineNumber));
    }

    return (num topOffset) {
      for (int i = offsetDigits.length - 1; i >= 0; i--) {
        if (topOffset >= offsetDigits[i].topOfLineNumber) {
          return offsetDigits[i].usableWidthLeftOfLineNumber;
        }
      }
      throw StateError('Could not find avilable width for icon');
    };
  });

  /// 1:1: `private readonly _layout`.
  late final IObservable<GutterIndicatorLayout?> _layout =
      derived<GutterIndicatorLayout?, void>(this, (IReader reader) {
    final GutterIndicatorState? s = _state.read(reader);
    if (s == null) {
      return null;
    }

    final dynamic layout = ((_editorObs as dynamic).layoutInfo
            as IObservable<Object?>)
        .read(reader);

    final num lineHeight = ((_editorObs as dynamic).observeLineHeightForLine(
            s.range.map((LineRange r, IReader _) => r.startLineNumber))
        as IObservable<num>)
        .read(reader);
    const int gutterViewPortPaddingLeft = 1;
    const int gutterViewPortPaddingTop = 2;

    // Entire gutter view from top left to bottom right
    final num gutterWidthWithoutPadding =
        ((layout as dynamic).decorationsLeft as num) +
            ((layout as dynamic).decorationsWidth as num) -
            ((layout as dynamic).glyphMarginLeft as num) -
            2 * gutterViewPortPaddingLeft;
    final num gutterHeightWithoutPadding =
        ((layout as dynamic).height as num) - 2 * gutterViewPortPaddingTop;
    final Rect gutterViewPortWithStickyScroll = Rect.fromLeftTopWidthHeight(
        gutterViewPortPaddingLeft,
        gutterViewPortPaddingTop,
        gutterWidthWithoutPadding,
        gutterHeightWithoutPadding);
    final Rect gutterViewPortWithoutStickyScrollWithoutPaddingTop =
        gutterViewPortWithStickyScroll.withTop(_stickyScrollHeight.read(reader));
    final Rect gutterViewPortWithoutStickyScroll =
        gutterViewPortWithStickyScroll.withTop(
            gutterViewPortWithoutStickyScrollWithoutPaddingTop.top +
                gutterViewPortPaddingTop);

    // The glyph margin area across all relevant lines
    // (`Rect.left/right` are `num`; the source's `OffsetRange.fromTo` takes
    // numbers, so the int-typed port rounds the same values.)
    final Rect gutterEditArea = Rect.fromRanges(
        OffsetRange.fromTo(gutterViewPortWithoutStickyScroll.left.round(),
            gutterViewPortWithoutStickyScroll.right.round()),
        s.lineOffsetRange.read(reader));

    // The gutter view container (pill)
    final num pillHeight = lineHeight;
    final num pillOffset = _verticalOffset.read(reader);
    final Rect pillFullyDockedRect =
        gutterEditArea.withHeight(pillHeight).translateY(pillOffset);
    final bool pillIsFullyDocked =
        gutterViewPortWithoutStickyScrollWithoutPaddingTop
            .containsRect(pillFullyDockedRect);

    // The icon which will be rendered in the pill
    final dynamic data = _data.read(reader);
    final dynamic customIcon =
        data == null ? null : (data as dynamic).customization?.icon;
    final IObservable<Object?> iconNoneDocked = customIcon != null
        ? constObservable<Object?>(customIcon)
        : _tabAction.map((String action, IReader _) => action == InlineEditTabAction.Accept
            ? GutterIndicatorCodicons.keyboardTab
            : GutterIndicatorCodicons.arrowRight);
    final IObservable<Object?> iconDocked = customIcon != null
        ? constObservable<Object?>(customIcon)
        : derived<Object?, void>(this, (IReader reader) {
            if (_isHoveredOverIconDebounced.read(reader) ||
                _isHoveredOverInlineEditDebounced.read(reader)) {
              return GutterIndicatorCodicons.check;
            }
            if (_tabAction.read(reader) == InlineEditTabAction.Accept) {
              return GutterIndicatorCodicons.keyboardTab;
            }
            final int cursorLineNumber = ((_editorObs as dynamic)
                        .cursorLineNumber as IObservable<int?>)
                    .read(reader) ??
                0;
            final int editStartLineNumber =
                s.range.read(reader).startLineNumber;
            return cursorLineNumber <= editStartLineNumber
                ? GutterIndicatorCodicons.keyboardTabAbove
                : GutterIndicatorCodicons.keyboardTabBelow;
          });

    const num idealIconAreaWidth = 22;
    num iconWidth(Rect pillRect) {
      final num availableIconAreaWidth = _availableWidthForIcon
              .read(reader)(pillRect.bottom +
          (((_editorObs as dynamic).editor as dynamic).getScrollTop() as num)) -
          gutterViewPortPaddingLeft;
      return _maxNum(_minNum(availableIconAreaWidth, idealIconAreaWidth),
          codiconSizePx);
    }

    if (pillIsFullyDocked) {
      final Rect pillRect = pillFullyDockedRect;

      num widthUntilLineNumberEnd;
      if ((layout as dynamic).lineNumbersWidth == 0) {
        widthUntilLineNumberEnd = _maxNum(
            0,
            _minNum(
                _maxNum(
                    ((layout as dynamic).lineNumbersLeft as num) -
                        gutterViewPortWithStickyScroll.left,
                    0),
                pillRect.width - idealIconAreaWidth));
      } else {
        widthUntilLineNumberEnd = _maxNum(
            ((layout as dynamic).lineNumbersLeft as num) +
                ((layout as dynamic).lineNumbersWidth as num) -
                gutterViewPortWithStickyScroll.left,
            0);
      }

      final Rect lineNumberRect = pillRect.withWidth(widthUntilLineNumberEnd);
      const num minimalIconWidthWithPadding = codiconSizePx + codiconPaddingPx;
      final num iconWidthValue =
          _minNum(pillRect.width - widthUntilLineNumberEnd, idealIconAreaWidth);
      final Rect iconRect = pillRect
          .withWidth(_maxNum(iconWidthValue, minimalIconWidthWithPadding))
          .translateX(widthUntilLineNumberEnd);
      final bool iconVisible = iconWidthValue >= minimalIconWidthWithPadding;

      return GutterIndicatorLayout(
        gutterEditArea: gutterEditArea,
        icon: iconDocked,
        iconDirection: GutterIndicatorIconDirection.right,
        iconRect: iconRect,
        iconVisible: iconVisible,
        pillRect: pillRect,
        lineNumberRect: lineNumberRect,
      );
    }

    // The area in which the pill could be partially docked
    final Rect? pillPartiallyDockedPossibleArea =
        gutterViewPortWithStickyScroll.intersect(gutterEditArea);
    final bool pillIsPartiallyDocked = pillPartiallyDockedPossibleArea != null &&
        pillPartiallyDockedPossibleArea.height >= pillHeight;

    if (pillIsPartiallyDocked) {
      // pillFullyDockedRect is outside viewport, move it into the viewport under
      // sticky scroll as we prefer the pill to not be on top of the sticky
      // scroll then move it into the possible area which will only cause it to
      // move if it has to be rendered on top of the sticky scroll
      final Rect pillRectMoved = pillFullyDockedRect
          .moveToBeContainedIn(gutterViewPortWithoutStickyScroll)
          .moveToBeContainedIn(pillPartiallyDockedPossibleArea);
      final Rect pillRect = pillRectMoved.withWidth(iconWidth(pillRectMoved));
      final Rect iconRect = pillRect;

      return GutterIndicatorLayout(
        gutterEditArea: gutterEditArea,
        icon: iconDocked,
        iconDirection: GutterIndicatorIconDirection.right,
        iconRect: iconRect,
        pillRect: pillRect,
        iconVisible: true,
      );
    }

    // pillFullyDockedRect is outside viewport, so move it into viewport
    final Rect pillRectMoved =
        pillFullyDockedRect.moveToBeContainedIn(gutterViewPortWithStickyScroll);
    final Rect pillRect = pillRectMoved.withWidth(iconWidth(pillRectMoved));
    final Rect iconRect = pillRect;

    // docked = pill was already in the viewport
    final String iconDirection = pillRect.top < pillFullyDockedRect.top
        ? GutterIndicatorIconDirection.top
        : GutterIndicatorIconDirection.bottom;

    return GutterIndicatorLayout(
      gutterEditArea: gutterEditArea,
      icon: iconNoneDocked,
      iconDirection: iconDirection,
      iconRect: iconRect,
      pillRect: pillRect,
      iconVisible: true,
    );
  });

  /// 1:1: `protected readonly _iconRef = n.ref<HTMLDivElement>()`.
  final GutterIndicatorNodeRef _iconRef = GutterIndicatorNodeRef();

  /// 1:1: `public readonly isVisible = this._layout.map(l => !!l)`.
  late final IObservable<bool> isVisible =
      _layout.map((GutterIndicatorLayout? l, IReader _) => l != null);

  /// 1:1: `protected readonly _hoverVisible = observableValue(this, false)`.
  final ISettableObservable<bool, void> _hoverVisible =
      observableValue<bool, void>('hoverVisible', false);

  /// 1:1: `public readonly isHoverVisible`.
  late final IObservable<bool> isHoverVisible = _hoverVisible;

  final ISettableObservable<bool, void> _isHoveredOverIcon =
      observableValue<bool, void>('isHoveredOverIcon', false);

  late final IObservable<bool> _isHoveredOverIconDebounced =
      debouncedObservable(_isHoveredOverIcon, 100);

  /// 1:1: `public readonly isHoveredOverIcon`.
  late final IObservable<bool> isHoveredOverIcon =
      _isHoveredOverIconDebounced;

  /// 1:1: `private readonly _onDidCloseWithCommand = this._register(new Emitter<string>())`.
  late final Emitter<String> _onDidCloseWithCommand = register(Emitter<String>());

  /// 1:1: `readonly onDidCloseWithCommand`.
  late final Event<String> onDidCloseWithCommand =
      _onDidCloseWithCommand.event;

  /// 1:1: `protected _showHover()`.
  void _showHover() {
    if (_hoverVisible.get()) {
      return;
    }

    final InlineEditsGutterIndicatorData? data = _data.get();
    if (data == null) {
      throw StateError('Gutter indicator data not available');
    }

    final DisposableStore disposableStore = DisposableStore();
    if (_showHoverContentFactory == null) {
      // No host wired: mirror the source's early bail-out when the menu
      // content cannot be created.
      disposableStore.dispose();
      return;
    }
    final dynamic content = disposableStore.add(
      _showHoverContentFactory!(
        _editorObs,
        data.gutterMenuData,
        (bool focusEditor, String? commandId) {
          if (focusEditor) {
            ((_editorObs as dynamic).editor as dynamic).focus();
          }
          if (commandId != null) {
            _onDidCloseWithCommand.fire(commandId);
          }
          (_hoverHandle as dynamic)?.dispose();
        },
      ),
    );
    final dynamic liveContent = (content as dynamic).toDisposableLiveElement();

    final dynamic isFocused = _createFocusTracker
        ?.call((liveContent as dynamic).element, disposableStore);
    // TODO@benibenj should this be removed?
    disposableStore.add(autorun((IReader reader) {
      _focusIsInMenu.set((isFocused as dynamic)?.read(reader) as bool? ?? false,
          null, null);
    }));
    disposableStore.add(toDisposable(() {
      _focusIsInMenu.set(false, null, null);
    }));

    final dynamic h =
        _showInstantHover?.call(_iconRef.element, (liveContent as dynamic).element);
    _hoverHandle = h;
    if (h != null) {
      _hoverVisible.set(true, null, null);
      disposableStore.add(((_editorObs as dynamic).editor as dynamic)
          .onDidScrollChange(() {
        (h as dynamic).dispose();
      }) as IDisposable);
      disposableStore.add((h as dynamic).onDispose(() {
        _hoverVisible.set(false, null, null);
        disposableStore.dispose();
      }) as IDisposable);
    } else {
      disposableStore.dispose();
    }
  }

  dynamic _hoverHandle;

  /// Host hook for `instantiationService.createInstance(GutterIndicatorMenuContent, ...)`.
  dynamic Function(
    dynamic editorObs,
    InlineSuggestionGutterMenuData menuData,
    void Function(bool focusEditor, String? commandId) onClose,
  )? _showHoverContentFactory;

  /// Installs the `GutterIndicatorMenuContent` factory used by `_showHover`.
  void setShowHoverContentFactory(
    dynamic Function(
      dynamic editorObs,
      InlineSuggestionGutterMenuData menuData,
      void Function(bool focusEditor, String? commandId) onClose,
    ) factory,
  ) {
    _showHoverContentFactory = factory;
  }

  /// 1:1: `private readonly _indicator = n.div({...}, mapOutFalsy(this._layout).map(...))`.
  late final GutterIndicatorNode _indicator = _buildIndicator();

  GutterIndicatorNode _buildIndicator() {
    return _dom.div(<String, Object?>{
      'class': 'inline-edits-view-gutter-indicator',
      'style': <String, Object?>{
        'position': 'absolute',
        'overflow': 'visible',
      },
    }, <Object?>[
      mapOutFalsy(_layout).map((Object? layoutOrFalsy, IReader _) {
        // 1:1: `.map(layout => !layout ? [] : [ ... ])`.
        if (layoutOrFalsy is! IObservable<GutterIndicatorLayout?>) {
          return <Object?>[];
        }
        final IObservable<GutterIndicatorLayout?> layout = layoutOrFalsy;
        return <Object?>[
          _dom.div(<String, Object?>{
            'style': <String, Object?>{
              'position': 'absolute',
              'background': asCssVariable(inlineEditIndicatorBackground),
              'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
              ...rectToProps((IReader reader) =>
                  layout.read(reader)?.gutterEditArea),
            },
          }, <Object?>[]),
          _dom.div(<String, Object?>{
            'class': 'icon',
            'ref': _iconRef,
            'tabIndex': 0,
            'onclick': () {
              final GutterIndicatorLayout? layout = _layout.get();
              final bool acceptOnClick = layout?.icon.get() ==
                  GutterIndicatorCodicons.check;

              final InlineEditsGutterIndicatorData? data = _data.get();
              if (data == null) {
                throw StateError('Gutter indicator data not available');
              }

              ((_editorObs as dynamic).editor as dynamic).focus();
              if (acceptOnClick) {
                data.model.accept();
              } else {
                data.model.jump();
              }
            },
            'onmouseenter': () {
              _isHoveredOverIcon.set(true, null, null);
              // TODO show hover when hovering ghost text etc.
              _showHover();
            },
            'onmouseleave': () => _isHoveredOverIcon.set(false, null, null),
            'style': <String, Object?>{
              'cursor': 'pointer',
              'zIndex': '20',
              'position': 'absolute',
              'backgroundColor':
                  _gutterIndicatorStyles.map((Map<String, String> v, IReader _) => v['background']),
              // eslint-disable-next-line local/code-no-any-casts
              '--vscodeIconForeground':
                  _gutterIndicatorStyles.map((Map<String, String> v, IReader _) => v['foreground']),
              'border': _gutterIndicatorStyles
                  .map((Map<String, String> v, IReader _) => '1px solid ${v['border']}'),
              'boxSizing': 'border-box',
              'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
              'display': 'flex',
              'justifyContent': layout.map((GutterIndicatorLayout? l, IReader _) =>
                  l?.iconDirection == GutterIndicatorIconDirection.bottom
                      ? 'flex-start'
                      : 'flex-end'),
              'transition': _modifierPressed.map((bool m, IReader _) =>
                  m ? '' : 'background-color 0.2s ease-in-out, width 0.2s ease-in-out'),
              ...rectToProps((IReader reader) => layout.read(reader)?.pillRect),
            },
          }, <Object?>[
            _dom.div(<String, Object?>{
              'className': 'line-number',
              'style': <String, Object?>{
                'lineHeight': layout.map((GutterIndicatorLayout? l, IReader _) =>
                    l?.lineNumberRect != null ? l!.lineNumberRect!.height : 0),
                'display': layout.map((GutterIndicatorLayout? l, IReader _) =>
                    l?.lineNumberRect != null ? 'flex' : 'none'),
                'alignItems': 'center',
                'justifyContent': 'flex-end',
                'width': layout.map((GutterIndicatorLayout? l, IReader _) =>
                    l?.lineNumberRect != null ? l!.lineNumberRect!.width : 0),
                'height': '100%',
                'color': _gutterIndicatorStyles
                    .map((Map<String, String> v, IReader _) => v['foreground']),
              },
            }, <Object?>[
              _lineNumberToRender,
            ]),
            _dom.div(<String, Object?>{
              'style': <String, Object?>{
                'transform': layout.map((GutterIndicatorLayout? l, IReader _) =>
                    'rotate(${getRotationFromDirection(l!.iconDirection)}deg)'),
                'transition': 'rotate 0.2s ease-in-out, opacity 0.2s ease-in-out',
                'display': 'flex',
                'alignItems': 'center',
                'justifyContent': 'center',
                'height': '100%',
                'opacity': layout.map((GutterIndicatorLayout? l, IReader _) =>
                    l?.iconVisible == true ? '1' : '0'),
                'marginRight': layout.map((GutterIndicatorLayout? l, IReader _) =>
                    l!.pillRect.width -
                    l.iconRect.width -
                    (l.lineNumberRect?.width ?? 0)),
                'width': layout.map(
                    (GutterIndicatorLayout? l, IReader _) => l!.iconRect.width),
                'position': 'relative',
                'right': layout.map((GutterIndicatorLayout? l, IReader _) =>
                    l?.iconDirection == GutterIndicatorIconDirection.top
                        ? '1px'
                        : '0'),
                'color': _data.map((InlineEditsGutterIndicatorData? d, IReader _) =>
                    d?.customization?.icon?.color != null
                        ? asCssVariable(d!.customization!.icon!.color!.id)
                        : null),
              },
            }, <Object?>[
              layout.map((GutterIndicatorLayout? l, IReader reader) =>
                  _dom.withStyles(
                      _dom.renderIcon(l!.icon.read(reader)),
                      <String, String>{
                    'fontSize': _toPx(_minNum(
                        l.iconRect.width - codiconPaddingPx, codiconSizePx)),
                  })),
            ]),
          ]),
        ];
      }),
    ]);
  }

  /// Test/replay seam: the resolved layout.
  GutterIndicatorLayout? get layoutNow => _layout.get();

  /// Test/replay seam: `_state`.
  GutterIndicatorState? get stateNow => _state.get();

  /// Test/replay seam: `_lineNumberToRender`.
  String get lineNumberToRenderNow => _lineNumberToRender.get();

  /// Test/replay seam: `_availableWidthForIcon(topOffset)`.
  num availableWidthForIconNow(num topOffset) =>
      _availableWidthForIcon.get()(topOffset);

  /// Test/replay seam: `_gutterIndicatorStyles`.
  Map<String, String> get gutterIndicatorStylesNow =>
      _gutterIndicatorStyles.get();

  /// Test/replay seam: `_showHover()`.
  void showHoverNow() => _showHover();

  /// Test/replay seam: `_isHoveredOverIcon.set(value, undefined)`.
  void setHoveredOverIconNow(bool value) =>
      _isHoveredOverIcon.set(value, null, null);

  /// Test/replay seam: `_hoverVisible`.
  bool get hoverVisibleNow => _hoverVisible.get();
}

/// The `offsetDigits` element of `_availableWidthForIcon`.
class _OffsetDigits {
  const _OffsetDigits(this.firstLineNumberWithDigitCount, this.topOfLineNumber,
      this.usableWidthLeftOfLineNumber);

  final int firstLineNumberWithDigitCount;
  final num topOfLineNumber;
  final num usableWidthLeftOfLineNumber;
}

/// 1:1: `function getRotationFromDirection(direction)`.
num getRotationFromDirection(String direction) {
  switch (direction) {
    case GutterIndicatorIconDirection.top:
      return 90;
    case GutterIndicatorIconDirection.bottom:
      return -90;
    case GutterIndicatorIconDirection.right:
      return 0;
  }
  throw StateError('Unexpected direction: $direction');
}

/// 1:1: `function toPx(n)`.
String _toPx(num n) => '${_jsNumber(n)}px';

/// JS `10 ** k` for the small exponents used here.
int _pow10(int k) {
  int v = 1;
  for (int i = 0; i < k; i++) {
    v *= 10;
  }
  return v;
}

num _minNum(num a, num b) => a < b ? a : b;

num _maxNum(num a, num b) => a > b ? a : b;

/// JS-style number rendering (`13` rather than `13.0`).
String _jsNumber(num value) {
  if (value is int) {
    return value.toString();
  }
  if (value == value.truncateToDouble()) {
    return value.toInt().toString();
  }
  return value.toString();
}

/// 1:1: `asCssVariable(inlineEditIndicatorBackground)` for hosts that render.
String get gutterIndicatorBackgroundCssVariable =>
    asCssVariable(inlineEditIndicatorBackground);

/// `PathBuilder` is re-exported so hosts building the indicator SVG do not
/// need a second import; the source uses it through `n`-built nodes.
typedef GutterIndicatorPathBuilder = PathBuilder;
