// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/peek_view/browser/peekView.ts @bfbf12b
// (298 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `PeekViewWidget extends ZoneWidget` from the batch952 port; the DOM nodes
//     it creates are `ZoneWidgetDom` children (the same injectable host).
//   * `ActionBar` / `IActionBarOptions` / `createActionViewItem` are actionbar
//     seams (that stack is unported): [_actionBarFactory] + [_createActionViewItem].
//   * `observableCodeEditor(editor).openedPeekWidgets` is a counter seam
//     ([openedPeekWidgetsOf] / [setOpenedPeekWidgetsOf]) because
//     `observableCodeEditor` is unported.
//   * `registerColor(...)` calls are kept as identifier constants; the registry
//     itself is ported but the theme contributions are wired by the host.
//   * `PeekContext.inPeekEditor` is a real `RawContextKey`.
// ---------------------------------------------------------------------------

import '../../../../base/common/actions.dart' show Action;
import '../../../../base/common/codicons.dart'
    show codiconsDerived;
import '../../../../base/common/color.dart' show Color;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/themables.dart' show ThemeIcon;
import '../../../../platform/contextkey/common/contextkey.dart'
    show RawContextKey;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../zone_widget/browser/zone_widget.dart'
    show IOptions, IStyles, ZoneWidget, ZoneWidgetDom;

/// 1:1: `IPeekViewService`.
abstract class IPeekViewService {
  void addExclusiveWidget(Object editor, PeekViewWidget widget);
}

/// 1:1: the singleton implementation registered for `IPeekViewService`.
class PeekViewService implements IPeekViewService {
  final Map<Object, ({PeekViewWidget widget, Object listener})> _widgets =
      <Object, ({PeekViewWidget widget, Object listener})>{};

  /// Replay view of the registered widgets (TS field is private).
  Map<Object, ({PeekViewWidget widget, Object listener})> get widgets =>
      _widgets;

  @override
  void addExclusiveWidget(Object editor, PeekViewWidget widget) {
    final ({PeekViewWidget widget, Object listener})? existing =
        _widgets[editor];
    if (existing != null) {
      (existing.listener as dynamic).dispose();
      existing.widget.dispose();
    }

    void remove() {
      final ({PeekViewWidget widget, Object listener})? data =
          _widgets[editor];
      if (data != null && identical(data.widget, widget)) {
        (data.listener as dynamic).dispose();
        _widgets.remove(editor);
      }
    }

    _widgets[editor] = (
      widget: widget,
      listener: widget.onDidClose((dynamic _) => remove()) as Object,
    );
  }
}

/// Injectable `observableCodeEditor(editor).openedPeekWidgets` seam.
int Function(Object editor) openedPeekWidgetsOf = (Object editor) => 0;
void Function(Object editor, int value) setOpenedPeekWidgetsOf =
    (Object editor, int value) {};

/// Injectable action-bar seams (the actionbar stack is unported).
abstract class PeekViewActionBarLike {
  void push(Action action, Map<String, Object?> options);
}

PeekViewActionBarLike Function(Object container, Map<String, Object?> options)?
    actionBarFactory;

/// `createActionViewItem.bind(undefined, instantiationService)` stand-in.
Object Function()? createActionViewItemHook;

/// 1:1: `ActionsOrientation.HORIZONTAL`.
const int ActionsOrientationHorizontal = 0;

/// 1:1: `namespace PeekContext`.
class PeekContext {
  static final RawContextKey<bool> inPeekEditor = RawContextKey<bool>(
      'inReferenceSearchEditor', true,
      'Whether the current code editor is embedded inside peek');

  static final Object notInPeekEditor = inPeekEditor.toNegated();
}

/// 1:1: `IPeekViewStyles extends IStyles`.
class IPeekViewStyles extends IStyles {
  IPeekViewStyles({
    super.frameColor,
    super.arrowColor,
    this.headerBackgroundColor,
    this.primaryHeadingColor,
    this.secondaryHeadingColor,
  });

  Color? headerBackgroundColor;
  Color? primaryHeadingColor;
  Color? secondaryHeadingColor;
}

/// 1:1: `IPeekViewOptions = IOptions & IPeekViewStyles & { supportOnTitleClick? }`.
class IPeekViewOptions extends IOptions {
  IPeekViewOptions({
    super.showArrow,
    super.showFrame,
    super.className,
    super.frameColor,
    super.arrowColor,
    super.keepEditorSelection,
    super.isAccessible,
    super.frameWidth,
    super.showInHiddenAreas,
    super.ordinal,
    this.headerBackgroundColor,
    this.primaryHeadingColor,
    this.secondaryHeadingColor,
    this.supportOnTitleClick,
  });

  Color? headerBackgroundColor;
  Color? primaryHeadingColor;
  Color? secondaryHeadingColor;
  bool? supportOnTitleClick;
}

/// 1:1: `defaultOptions`.
final Map<String, Object?> peekViewDefaultOptions = <String, Object?>{
  'headerBackgroundColor': Color.white,
  'primaryHeadingColor': Color.fromHex('#333333'),
  'secondaryHeadingColor': Color.fromHex('#6c6c6cb3'),
};

/// 1:1: a `dom.$()`-created element.
class PeekViewElement implements ZoneWidgetDom {
  PeekViewElement(this.selector);

  final String selector;
  String innerText = '';
  String styleHeight = '';
  String styleLineHeight = '';
  String styleBackgroundColor = '';
  String styleColor = '';
  String styleBorderColor = '';
  bool shown = true;
  final Map<String, String> attributes = <String, String>{};
  final List<String> classNames = <String>[];
  final List<Object> children = <Object>[];

  @override
  void setAttribute(String name, String value) => attributes[name] = value;
  @override
  void appendChild(Object child) => children.add(child);
  @override
  void setStyle(String property, String value) {
    switch (property) {
      case 'height':
        styleHeight = value;
      case 'lineHeight':
        styleLineHeight = value;
      case 'backgroundColor':
        styleBackgroundColor = value;
      case 'color':
        styleColor = value;
      case 'borderColor':
        styleBorderColor = value;
    }
  }

  @override
  Object createChild() => PeekViewElement(selector);
  @override
  void addClassName(String name) => classNames.add(name);
  @override
  Object get classList => this;
  @override
  Object get style => this;
}

/// 1:1: `export abstract class PeekViewWidget extends ZoneWidget`.
abstract class PeekViewWidget extends ZoneWidget {
  PeekViewWidget(
    Object editor,
    IPeekViewOptions options,
    this.instantiationService,
  ) : super(editor, options) {
    // 1:1: `objects.mixin(this.options, defaultOptions, false)` — the port's
    // options carrier is a typed object, so the merge writes the three fields.
    final IPeekViewOptions o = opts as IPeekViewOptions;
    o.headerBackgroundColor ??=
        peekViewDefaultOptions['headerBackgroundColor'] as Color?;
    o.primaryHeadingColor ??=
        peekViewDefaultOptions['primaryHeadingColor'] as Color?;
    o.secondaryHeadingColor ??=
        peekViewDefaultOptions['secondaryHeadingColor'] as Color?;

    final int opened = openedPeekWidgetsOf(this.editor);
    setOpenedPeekWidgetsOf(this.editor, opened + 1);
  }

  final Object instantiationService;

  late final Emitter<PeekViewWidget> _onDidClose =
      Emitter<PeekViewWidget>();

  /// 1:1: `readonly onDidClose`.
  Event<PeekViewWidget> get onDidClose => _onDidClose.event;

  bool? _disposed;

  PeekViewElement? headElement;
  PeekViewElement? titleElement;
  PeekViewElement? primaryHeading;
  PeekViewElement? secondaryHeading;
  PeekViewElement? metaHeading;
  PeekViewActionBarLike? actionbarWidget;
  PeekViewElement? bodyElement;

  @override
  void dispose() {
    if (_disposed != true) {
      _disposed = true; // prevent consumers who dispose on onDidClose from looping
      super.dispose();
      _onDidClose.fire(this);
      _onDidClose.dispose();

      final int opened = openedPeekWidgetsOf(editor);
      setOpenedPeekWidgetsOf(editor, opened - 1);
    }
  }

  @override
  void style(IStyles styles) {
    final IOptions options = opts;
    if (styles is IPeekViewStyles) {
      if (styles.headerBackgroundColor != null) {
        (options as IPeekViewOptions).headerBackgroundColor =
            styles.headerBackgroundColor;
      }
      if (styles.primaryHeadingColor != null) {
        (options as IPeekViewOptions).primaryHeadingColor =
            styles.primaryHeadingColor;
      }
      if (styles.secondaryHeadingColor != null) {
        (options as IPeekViewOptions).secondaryHeadingColor =
            styles.secondaryHeadingColor;
      }
    }
    super.style(styles);
  }

  @override
  @override
  void applyStyles() {
    super.applyStyles();
    final IPeekViewOptions options = opts as IPeekViewOptions;
    if (headElement != null && options.headerBackgroundColor != null) {
      headElement!.styleBackgroundColor =
          options.headerBackgroundColor!.toString();
    }
    if (primaryHeading != null && options.primaryHeadingColor != null) {
      primaryHeading!.styleColor = options.primaryHeadingColor!.toString();
    }
    if (secondaryHeading != null && options.secondaryHeadingColor != null) {
      secondaryHeading!.styleColor =
          options.secondaryHeadingColor!.toString();
    }
    if (bodyElement != null && options.frameColor != null) {
      bodyElement!.styleBorderColor = options.frameColor!.toString();
    }
  }

  @override
  void fillContainer(ZoneWidgetDom container) {
    setCssClass('peekview-widget');

    headElement = PeekViewElement('.head');
    bodyElement = PeekViewElement('.body');

    _fillHead(headElement!);
    fillBody(bodyElement!);

    container.appendChild(headElement!);
    container.appendChild(bodyElement!);
  }

  void _fillHead(Object container, [bool? noCloseAction]) {
    titleElement = PeekViewElement('.peekview-title');
    if ((opts as IPeekViewOptions).supportOnTitleClick == true) {
      titleElement!.classNames.add('clickable');
      // 1:1: `dom.addStandardDisposableListener(this._titleElement, 'click',
      // event => this._onTitleClick(event))`
      final void Function()? click = _titleClickHook;
      if (click != null) {
        // The host wires the listener; the callback is `_onTitleClick`.
        titleClickCallback = click;
      }
    }
    headElement!.appendChild(titleElement!);

    _fillTitleIcon(titleElement!);
    primaryHeading = PeekViewElement('span.filename');
    secondaryHeading = PeekViewElement('span.dirname');
    metaHeading = PeekViewElement('span.meta');
    titleElement!.appendChild(primaryHeading!);
    titleElement!.appendChild(secondaryHeading!);
    titleElement!.appendChild(metaHeading!);

    final PeekViewElement actionsContainer = PeekViewElement('.peekview-actions');
    headElement!.appendChild(actionsContainer);

    final Map<String, Object?> actionBarOptions = _getActionBarOptions();
    actionbarWidget = actionBarFactory?.call(actionsContainer, actionBarOptions);

    if (noCloseAction != true) {
      final PeekViewActionBarLike? bar = actionbarWidget;
      if (bar != null) {
        bar.push(
          Action(
            'peekview.close',
            'Close',
            ThemeIcon.asClassName(codiconsDerived['close']!),
            true,
            ([Object? _]) async => dispose(),
          ),
          <String, Object?>{'label': false, 'icon': true},
        );
      }
    }
  }

  void _fillTitleIcon(Object container) {}

  Map<String, Object?> _getActionBarOptions() => <String, Object?>{
        'actionViewItemProvider': createActionViewItemHook,
        'orientation': ActionsOrientationHorizontal,
      };

  /// 1:1: `_onTitleClick(event)` — "implement me if supportOnTitleClick
  /// option is set". Kept as the wiring point for the host's click listener.
  // ignore: unused_element
  void _onTitleClick(Object event) {
    // implement me if supportOnTitleClick option is set
  }

  /// 1:1: `setTitle(primaryHeading, secondaryHeading?)`.
  void setTitle(String primaryHeadingText, [String? secondaryHeadingText]) {
    if (primaryHeading != null && secondaryHeading != null) {
      primaryHeading!.innerText = primaryHeadingText;
      primaryHeading!.setAttribute('title', primaryHeadingText);
      if (secondaryHeadingText != null && secondaryHeadingText.isNotEmpty) {
        secondaryHeading!.innerText = secondaryHeadingText;
      } else {
        secondaryHeading!.innerText = '';
      }
    }
  }

  /// 1:1: `setMetaTitle(value)`.
  void setMetaTitle(String value) {
    if (metaHeading != null) {
      if (value.isNotEmpty) {
        metaHeading!.innerText = value;
        metaHeading!.shown = true;
      } else {
        metaHeading!.shown = false;
      }
    }
  }

  /// 1:1: `protected abstract _fillBody(container)`.
  void fillBody(Object container);

  @override
  void doLayout(int heightInPixel, int widthInPixel) {
    if (!isShowing && heightInPixel < 0) {
      // Looks like the view zone got folded away!
      dispose();
      return;
    }

    final int lineHeight =
        (editor as dynamic).getOption(EditorOption.lineHeight) as int;
    final int headHeight = (lineHeight * 1.2).ceil();
    final int bodyHeight =
        _round(heightInPixel - (headHeight + 1 /* the border-top width */));

    doLayoutHead(headHeight, widthInPixel);
    doLayoutBody(bodyHeight, widthInPixel);
  }

  void doLayoutHead(int heightInPixel, int widthInPixel) {
    if (headElement != null) {
      headElement!.styleHeight = '${heightInPixel}px';
      headElement!.styleLineHeight = headElement!.styleHeight;
    }
  }

  void doLayoutBody(int heightInPixel, int widthInPixel) {
    if (bodyElement != null) {
      bodyElement!.styleHeight = '${heightInPixel}px';
    }
  }

  /// 1:1: `setCssClass(className)` (ZoneWidget helper used by `_fillContainer`).
  void setCssClass(String className) {}
}

/// `Math.round` helper (Dart's `double.round()` is equivalent).
int _round(num value) => value.round();

/// Injectable title-click listener installer (`dom.addStandardDisposableListener`).
void Function()? _titleClickHook;
void Function()? titleClickCallback;

// ---------------------------------------------------------------------------
// Theme color identifiers (1:1 with the `registerColor(...)` calls).
// ---------------------------------------------------------------------------
const String peekViewTitleBackground = 'peekViewTitle.background';
const String peekViewTitleForeground = 'peekViewTitleLabel.foreground';
const String peekViewTitleInfoForeground = 'peekViewTitleDescription.foreground';
const String peekViewBorder = 'peekView.border';
const String peekViewResultsBackground = 'peekViewResult.background';
const String peekViewResultsMatchForeground = 'peekViewResult.lineForeground';
const String peekViewResultsFileForeground = 'peekViewResult.fileForeground';
const String peekViewResultsSelectionBackground =
    'peekViewResult.selectionBackground';
const String peekViewResultsSelectionForeground =
    'peekViewResult.selectionForeground';
const String peekViewEditorBackground = 'peekViewEditor.background';
const String peekViewEditorGutterBackground = 'peekViewEditorGutter.background';
const String peekViewEditorStickyScrollBackground =
    'peekViewEditorStickyScroll.background';
const String peekViewEditorStickyScrollGutterBackground =
    'peekViewEditorStickyScrollGutter.background';
const String peekViewResultsMatchHighlight =
    'peekViewResult.matchHighlightBackground';
const String peekViewEditorMatchHighlight =
    'peekViewEditor.matchHighlightBackground';
const String peekViewEditorMatchHighlightBorder =
    'peekViewEditor.matchHighlightBorder';
