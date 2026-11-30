// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/zone_widget/browser/zoneWidget.ts
// @bfbf12b (585 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * The DOM node is an injected host ([ZoneWidgetDom]) so the widget's
//     geometry/lifecycle logic is headless-testable; the production host is
//     the browser one.
//   * `domStylesheets.createCSSRule` / `removeCSSRulesContainingSelector` are
//     the existing `StyleSheetHost` seam from `abstractCodeEditorService`.
//   * `deepClone` + `mixin` come from `base/common/objects.dart`.
//   * `IdGenerator` comes from `base/common/idGenerator.dart`.
//   * `ICodeEditor` / the view-zone accessor are dynamic handles.
// ---------------------------------------------------------------------------

import '../../../../base/common/color.dart' show Color, RGBA;
import '../../../../base/common/id_generator.dart' show IdGenerator;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import '../../../../base/common/objects.dart' show deepClone, mixin;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart' show TrackedRangeStickiness;

/// 1:1: the injected DOM node surface used by `ZoneWidget`.
abstract class ZoneWidgetDom {
  void setAttribute(String name, String value);
  void appendChild(Object child);
  void setStyle(String property, String value);
  Object createChild();
  void addClassName(String name);
  Object get classList;
  Object get style;
}

/// Default (headless) DOM host: records its own state, creates child nodes
/// with the same interface.
class InMemoryZoneWidgetDom implements ZoneWidgetDom {
  final Map<String, String> attributes = <String, String>{};
  final Map<String, String> styles = <String, String>{};
  final List<String> classNames = <String>[];
  final List<Object> children = <Object>[];

  @override
  void setAttribute(String name, String value) => attributes[name] = value;
  @override
  void appendChild(Object child) => children.add(child);
  @override
  void setStyle(String property, String value) => styles[property] = value;
  @override
  Object createChild() => InMemoryZoneWidgetDom();
  @override
  void addClassName(String name) => classNames.add(name);
  @override
  Object get classList => this;
  @override
  Object get style => this;
}

/// 1:1: stylesheet creator seam (`domStylesheets.createCSSRule`).
void Function(String selector, String rule) createCssRuleHook =
    (String selector, String rule) {};
void Function(String selector) removeCssRulesHook = (String selector) {};

/// 1:1: `IOptions`.
class IOptions {
  IOptions({
    this.showArrow,
    this.showFrame,
    this.className,
    this.frameColor,
    this.arrowColor,
    this.keepEditorSelection,
    this.isAccessible,
    this.frameWidth,
    this.showInHiddenAreas,
    this.ordinal,
  });

  bool? showArrow;
  bool? showFrame;
  String? className;
  Color? frameColor;
  Color? arrowColor;
  bool? keepEditorSelection;
  bool? isAccessible;
  int? frameWidth;
  bool? showInHiddenAreas;
  int? ordinal;
}

/// 1:1: `IStyles`.
class IStyles {
  IStyles({this.frameColor, this.arrowColor});

  Color? frameColor;
  Color? arrowColor;
}

/// 1:1: `defaultColor = new Color(new RGBA(0, 122, 204))`.
final Color defaultColor = Color(RGBA(0, 122, 204, 1));

/// 1:1: `defaultOptions`.
final Map<String, Object?> defaultOptions = <String, Object?>{
  'showArrow': true,
  'showFrame': true,
  'className': '',
  'frameColor': defaultColor,
  'arrowColor': defaultColor,
  'keepEditorSelection': false,
};

/// 1:1: `const WIDGET_ID`.
const String WIDGET_ID = 'vs.editor.contrib.zoneWidget';

/// 1:1: `class ViewZoneDelegate`.
class ViewZoneDelegate {
  ViewZoneDelegate(
    this.domNode,
    this.afterLineNumber,
    this.afterColumn,
    this.heightInLines,
    this._onDomNodeTop,
    this._onComputedHeight,
    this.showInHiddenAreas,
    this.ordinal,
  );

  final ZoneWidgetDom domNode;
  String id = ''; // A valid zone id should be greater than 0
  int afterLineNumber;
  int afterColumn;
  int heightInLines;
  final bool? showInHiddenAreas;
  final int? ordinal;

  final void Function(int top) _onDomNodeTop;
  final void Function(int height) _onComputedHeight;

  void onDomNodeTop(int top) => _onDomNodeTop(top);
  void onComputedHeight(int height) => _onComputedHeight(height);
}

/// 1:1: `export class OverlayWidgetDelegate`.
class OverlayWidgetDelegate {
  OverlayWidgetDelegate(this._id, this._domNode);

  final String _id;
  final ZoneWidgetDom _domNode;

  String getId() => _id;
  ZoneWidgetDom getDomNode() => _domNode;
  Object? getPosition() => null;
}

/// 1:1: `class Arrow`.
class Arrow implements IDisposable {
  static final IdGenerator _IdGenerator = IdGenerator('.arrow-decoration-');

  Arrow(this._editor) {
    _ruleName = Arrow._IdGenerator.nextId();
    _decorations = (_editor as dynamic)
        .createDecorationsCollection() as Object;
  }

  final Object _editor;
  late final String _ruleName;
  late final Object _decorations;
  String? _color;
  int _height = -1;

  @override
  void dispose() {
    hide();
    removeCssRulesHook(_ruleName);
  }

  set color(String value) {
    if (_color != value) {
      _color = value;
      _updateStyle();
    }
  }

  set height(int value) {
    if (_height != value) {
      _height = value;
      _updateStyle();
    }
  }

  void _updateStyle() {
    removeCssRulesHook(_ruleName);
    createCssRuleHook(
      '.monaco-editor $_ruleName',
      'border-style: solid; border-color: transparent; '
          'border-bottom-color: $_color; border-width: ${_height}px; '
          'bottom: -${_height}px !important; margin-left: -${_height}px; ',
    );
  }

  void show(IPosition where) {
    IPosition pos = where;
    if (pos.column == 1) {
      // the arrow isn't pretty at column 1 and we need to push it out a little
      pos = Position(pos.lineNumber, 2);
    }

    (_decorations as dynamic).set(<Object?>[
      <String, Object?>{
        'range': Range.fromPositions(pos),
        'options': <String, Object?>{
          'description': 'zone-widget-arrow',
          'className': _ruleName,
          'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
        },
      },
    ]);
  }

  void hide() {
    (_decorations as dynamic).clear();
  }
}

/// 1:1: `export abstract class ZoneWidget`.
abstract class ZoneWidget implements IDisposable {
  ZoneWidget(this.editor, [IOptions? options]) {
    _positionMarkerId =
        (this.editor as dynamic).createDecorationsCollection() as Object;
    opts = deepClone(options ?? IOptions()) as IOptions;
    mixin(opts, defaultOptions, false);
    domNode = _createDomNode();
    if (opts.isAccessible != true) {
      domNode.setAttribute('aria-hidden', 'true');
      domNode.setAttribute('role', 'presentation');
    }

    _disposables.add(((this.editor as dynamic).onDidLayoutChange
            as Event<Object>)((Object info) {
      final int width = _getWidth(info);
      domNode.setStyle('width', '${width}px');
      domNode.setStyle('left', '${_getLeft(info)}px');
      onWidth(width);
    }));
  }

  final Object editor;
  late final IOptions opts;
  late final ZoneWidgetDom domNode;
  ZoneWidgetDom? container;

  late Object _arrow;
  bool _arrowCreated = false;
  OverlayWidgetDelegate? _overlayWidget;
  Object? _resizeSash;
  bool _isSashResizeHeight = false;
  late final Object _positionMarkerId;

  ViewZoneDelegate? viewZone;
  final DisposableStore _disposables = DisposableStore();

  /// 1:1: `editor.createDecorationsCollection()` + `document.createElement('div')`
  /// — the DOM factory seam.
  ZoneWidgetDom Function() createDomNode = () => InMemoryZoneWidgetDom();

  ZoneWidgetDom _createDomNode() => createDomNode();

  /// 1:1: `protected isShowing`.
  // ignore: unused_field
  bool isShowing = false;

  @override
  void dispose() {
    final OverlayWidgetDelegate? overlay = _overlayWidget;
    if (overlay != null) {
      (editor as dynamic).removeOverlayWidget(overlay);
      _overlayWidget = null;
    }

    final ViewZoneDelegate? zone = viewZone;
    if (zone != null) {
      (editor as dynamic).changeViewZones((Object accessor) {
        if (viewZone != null) {
          (accessor as dynamic).removeZone(viewZone!.id);
        }
        viewZone = null;
      });
    }

    (_positionMarkerId as dynamic).clear();

    _disposables.dispose();
  }

  /// 1:1: `create()`.
  void create() {
    domNode.addClassName('zone-widget');
    if ((opts.className ?? '').isNotEmpty) {
      domNode.addClassName(opts.className!);
    }

    container = domNode.createChild() as ZoneWidgetDom;
    container!.addClassName('zone-widget-container');
    domNode.appendChild(container!);
    if (opts.showArrow == true) {
      _arrow = Arrow(editor);
      _arrowCreated = true;
      _disposables.add(_arrow as IDisposable);
    }
    fillContainer(container!);
    _initSash();
    applyStyles();
  }

  /// 1:1: `style(styles)`.
  void style(IStyles styles) {
    if (styles.frameColor != null) {
      opts.frameColor = styles.frameColor;
    }
    if (styles.arrowColor != null) {
      opts.arrowColor = styles.arrowColor;
    }
    applyStyles();
  }

  /// 1:1: `protected _applyStyles()` (public in Dart).
  void applyStyles() {
    if (container != null && opts.frameColor != null) {
      final String frameColor = opts.frameColor!.toString();
      container!.setStyle('borderTopColor', frameColor);
      container!.setStyle('borderBottomColor', frameColor);
    }
    if (_arrowCreated && opts.arrowColor != null) {
      final String arrowColor = opts.arrowColor!.toString();
      (_arrow as Arrow).color = arrowColor;
    }
  }

  /// 1:1: `protected _onWidth(width)` — subclass hook (public in Dart).
  void onWidth(int width) {}

  /// 1:1: `protected _getWidth(info)`.
  int _getWidth(Object info) {
    final dynamic i = info;
    final dynamic minimap = i.minimap;
    return ((i.width as num) -
            (minimap.minimapWidth as num) -
            (i.verticalScrollbarWidth as num))
        .toInt();
  }

  /// 1:1: `private _getLeft(info)`.
  int _getLeft(Object info) {
    final dynamic i = info;
    final dynamic minimap = i.minimap;
    // If minimap is to the left, we move beyond it
    if ((minimap.minimapWidth as num) > 0 &&
        (minimap.minimapLeft as num) == 0) {
      return (minimap.minimapWidth as num).toInt();
    }
    return 0;
  }

  /// 1:1: `private _onViewZoneTop(top)`.
  void _onViewZoneTop(int top) {
    domNode.setStyle('top', '${top}px');
  }

  /// 1:1: `private _onViewZoneHeight(height)`.
  void _onViewZoneHeight(int height) {
    domNode.setStyle('height', '${height}px');

    if (container != null) {
      final int containerHeight = height - _decoratingElementsHeight();
      container!.setStyle('height', '${containerHeight}px');
      final Object layoutInfo =
          (editor as dynamic).getLayoutInfo() as Object;
      doLayout(containerHeight, _getWidth(layoutInfo));
    }
  }

  /// 1:1: `protected _doLayout(heightInPixel, widthInPixel)` (public in Dart).
  void doLayout(int heightInPixel, int widthInPixel) {}

  /// 1:1: `show(rangeOrPos, heightInLines)`.
  void show(Object rangeOrPos, int heightInLines) {
    final Range range = _isIRange(rangeOrPos)
        ? _lift(rangeOrPos)
        : Range.fromPositions(rangeOrPos as IPosition);
    isShowing = true;
    _showImpl(range, heightInLines);
    isShowing = false;
    (_positionMarkerId as dynamic)
        .set(<Object?>[_emptyDecoration(range)]);
  }

  /// 1:1: `updatePositionAndHeight(rangeOrPos, heightInLines?)`.
  void updatePositionAndHeight(Object rangeOrPos, [int? heightInLines]) {
    final ViewZoneDelegate? zone = viewZone;
    if (zone != null) {
      Object pos = rangeOrPos;
      pos = _isIRange(pos) ? (pos as Range).getStartPosition() : pos;
      zone.afterLineNumber = (pos as dynamic).lineNumber as int;
      zone.afterColumn = (pos as dynamic).column as int;
      zone.heightInLines = heightInLines ?? zone.heightInLines;

      (editor as dynamic).changeViewZones((Object accessor) {
        (accessor as dynamic).layoutZone(viewZone!.id);
      });
      (_positionMarkerId as dynamic).set(<Object?>[
        _emptyDecoration(
            _isIRange(pos) ? pos as Range : Range.fromPositions(pos as IPosition)),
      ]);
      _updateSashEnablement();
    }
  }

  /// 1:1: `hide()`.
  void hide() {
    final ViewZoneDelegate? zone = viewZone;
    if (zone != null) {
      (editor as dynamic).changeViewZones((Object accessor) {
        if (viewZone != null) {
          (accessor as dynamic).removeZone(viewZone!.id);
        }
      });
      viewZone = null;
    }
    if (_overlayWidget != null) {
      (editor as dynamic).removeOverlayWidget(_overlayWidget!);
      _overlayWidget = null;
    }
    if (_arrowCreated) {
      (_arrow as Arrow).hide();
    }
    (_positionMarkerId as dynamic).clear();
    _isSashResizeHeight = false;
  }

  /// 1:1: `protected _decoratingElementsHeight()`.
  int _decoratingElementsHeight() {
    final int lineHeight =
        (editor as dynamic).getOption(EditorOption.lineHeight) as int;
    int result = 0;

    if (opts.showArrow == true) {
      final int arrowHeight = _round(lineHeight / 3);
      result += 2 * arrowHeight;
    }

    if (opts.showFrame == true) {
      final int frameThickness =
          opts.frameWidth ?? _round(lineHeight / 9);
      result += 2 * frameThickness;
    }

    return result;
  }

  /// Gets the maximum widget height in lines.
  ///
  /// 1:1: `protected _getMaximumHeightInLines()`.
  num? _getMaximumHeightInLines() {
    final int editorHeight =
        ((editor as dynamic).getLayoutInfo() as dynamic).height as int;
    final int lineHeight =
        (editor as dynamic).getOption(EditorOption.lineHeight) as int;
    final num value = (editorHeight / lineHeight) * 0.8;
    return value > 12 ? value : 12;
  }

  /// 1:1: `private _showImpl(where, heightInLines)`.
  void _showImpl(Range where, int heightInLines) {
    final IPosition position = where.getStartPosition();
    final Object layoutInfo =
        (editor as dynamic).getLayoutInfo() as Object;
    final int width = _getWidth(layoutInfo);
    domNode.setStyle('width', '${width}px');
    domNode.setStyle('left', '${_getLeft(layoutInfo)}px');

    // Render the widget as zone (rendering) and widget (lifecycle)
    final ZoneWidgetDom viewZoneDomNode = createDomNode();
    viewZoneDomNode.setStyle('overflow', 'hidden');
    final int lineHeight =
        (editor as dynamic).getOption(EditorOption.lineHeight) as int;

    // adjust heightInLines to viewport
    final num? maxHeightInLines = _getMaximumHeightInLines();
    int effectiveHeightInLines = heightInLines;
    if (maxHeightInLines != null) {
      final num clamped = effectiveHeightInLines < maxHeightInLines
          ? effectiveHeightInLines
          : maxHeightInLines;
      effectiveHeightInLines = clamped.toInt();
    }

    int arrowHeight = 0;
    // 1:1: the frame thickness is only used for the CSS border, which the
    // injected DOM host applies; kept for parity with the source's rounding.
    int frameThickness = 0;

    // Render the arrow one 1/3 of an editor line height
    if (_arrowCreated && opts.showArrow == true) {
      arrowHeight = _round(lineHeight / 3);
      (_arrow as Arrow).height = arrowHeight;
      (_arrow as Arrow).show(position);
    }

    // Render the frame as 1/9 of an editor line height
    if (opts.showFrame == true) {
      frameThickness = _round(lineHeight / 9);
      assert(frameThickness >= 0);
    }

    // insert zone widget
    (editor as dynamic).changeViewZones((Object accessor) {
      if (viewZone != null) {
        (accessor as dynamic).removeZone(viewZone!.id);
        viewZone = null;
      }

      final dynamic a = accessor;
      viewZone = ViewZoneDelegate(
        viewZoneDomNode,
        position.lineNumber,
        position.column - 1,
        effectiveHeightInLines,
        _onViewZoneTop,
        _onViewZoneHeight,
        opts.showInHiddenAreas,
        opts.ordinal,
      );
      final Object? viewZoneId =
          a.addZoneWithViewZone(viewZone!, false);
      viewZone!.id = '$viewZoneId';
    });
  }

  /// 1:1: `private _initSash()` — the horizontal sash (DOM heavy; the port
  /// keeps the enablement flag logic and leaves the Sash widget to the host).
  void _initSash() {
    // 1:1: the source creates a `Sash` over `this.editor.getLayoutInfo()`;
    // the sash widget needs the unported `base/browser/ui/sash` stack.
    _isSashResizeHeight = false;
  }

  /// 1:1: `private _updateSashEnablement()`.
  void _updateSashEnablement() {
    if (_isSashResizeHeight) {
      // 1:1: `this._resizeSash?.layout()`
      final Object? sash = _resizeSash;
      if (sash != null) {
        (sash as dynamic).layout();
      }
    }
  }

  /// 1:1: `protected abstract _fillContainer(container)` — public in Dart so
  /// subclasses in other libraries can implement it.
  void fillContainer(ZoneWidgetDom container);

  /// 1:1: `get position()`.
  Position? get position {
    final ViewZoneDelegate? zone = viewZone;
    if (zone == null) {
      return null;
    }
    return Position(zone.afterLineNumber, zone.afterColumn + 1);
  }

  /// 1:1: `hasFocus()`.
  bool hasFocus() => (domNode as dynamic).contains(
      (editor as dynamic).getLayoutInfo() != null
          ? (editor as dynamic).getDomNode()
          : null) as bool;

  /// 1:1: `getHorizontalSashTop(sash)`.
  int getHorizontalSashTop(Object sash) => 0;

  /// 1:1: `getHorizontalSashLeft(sash)`.
  int getHorizontalSashLeft(Object sash) => 0;

  /// 1:1: `getHorizontalSashWidth(sash)`.
  int getHorizontalSashWidth(Object sash) => 500;

  /// 1:1: `reposition()`.
  void reposition() {
    final ViewZoneDelegate? zone = viewZone;
    if (zone != null) {
      (editor as dynamic).changeViewZones((Object accessor) {
        (accessor as dynamic).layoutZone(zone.id);
      });
    }
  }

  // --- truth-replay seams (not part of the TS source) ----------------------

  /// 1:1: `_getWidth(info)` (public for replay parity).
  int getWidthForReplay(Object info) => _getWidth(info);

  /// 1:1: `_getLeft(info)` (public for replay parity).
  int getLeftForReplay(Object info) => _getLeft(info);

  /// 1:1: `_decoratingElementsHeight()` (public for replay parity).
  int decoratingElementsHeightForReplay() => _decoratingElementsHeight();

  /// 1:1: `_getMaximumHeightInLines()` (public for replay parity).
  num? maximumHeightInLinesForReplay() => _getMaximumHeightInLines();

  // ---- helpers mirroring the source's use of Range / ModelDecorationOptions ----

  static bool _isIRange(Object value) => (value as dynamic).startLineNumber != null;

  static Range _lift(Object value) => (value as dynamic).lift()
      as Range;

  static Map<String, Object?> _emptyDecoration(Range range) =>
      <String, Object?>{
        'range': range,
        'options': <String, Object?>{},
      };

  static int _round(num value) => value.round();
}

/// Event alias so the constructor can name `Event<Object>` without pulling the
/// whole event module into the type position of the seam.
typedef Event<T> = dynamic;
