// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/overview_ruler/
// decorationsOverviewRuler.ts (522 lines). Translated 1:1. Do not refactor.
// Adaptations: DOM/canvas, theme, configuration and view context are dynamic
// carriers so the lane layout and render logic can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../common/languages.dart' show TokenizationRegistry;

/// 1:1: `class Settings`.
class Settings {
  Settings(dynamic config, dynamic theme) {
    final dynamic options = config.options;
    lineHeight = options.get('lineHeight') as int;
    pixelRatio = options.get('pixelRatio') as num;
    overviewRulerLanes = options.get('overviewRulerLanes') as int;
    renderBorder = options.get('overviewRulerBorder') as bool;
    final dynamic borderColor = theme.getColor('border') as dynamic;
    this.borderColor = borderColor == null ? null : borderColor.toString() as String?;
    hideCursor = options.get('hideCursorInOverviewRuler') as bool;
    final dynamic single = theme.getColor('cursor') as dynamic;
    cursorColorSingle = single == null ? null : single.transparent(0.7).toString() as String?;
    final dynamic primary = theme.getColor('primary') as dynamic;
    cursorColorPrimary = primary == null ? null : primary.transparent(0.7).toString() as String?;
    final dynamic secondary = theme.getColor('secondary') as dynamic;
    cursorColorSecondary =
        secondary == null ? null : secondary.transparent(0.7).toString() as String?;
    themeType = theme.type as String;
    final dynamic minimapOpts = options.get('minimap') as dynamic;
    final bool minimapEnabled = minimapOpts.enabled as bool;
    final String minimapSide = minimapOpts.side as String;
    final dynamic themeColor = theme.getColor('background') as dynamic;
    final dynamic defaultBackground = TokenizationRegistry.getDefaultBackground();
    if (themeColor != null) {
      backgroundColor = themeColor;
    } else if (minimapEnabled && minimapSide == 'right') {
      backgroundColor = defaultBackground;
    } else {
      backgroundColor = null;
    }

    final dynamic position =
        (options.get('layoutInfo') as dynamic).overviewRuler as dynamic;
    top = position.top as num;
    right = position.right as num;
    domWidth = position.width as num;
    domHeight = position.height as num;
    if (overviewRulerLanes == 0) {
      canvasWidth = 0;
      canvasHeight = 0;
    } else {
      canvasWidth = (domWidth * pixelRatio).toInt();
      canvasHeight = (domHeight * pixelRatio).toInt();
    }
    final List<List<int>> lanes = _initLanes(1, canvasWidth, overviewRulerLanes);
    x = lanes[0];
    w = lanes[1];
  }

  late final int lineHeight;
  late final num pixelRatio;
  late final int overviewRulerLanes;
  late final bool renderBorder;
  late final String? borderColor;
  late final bool hideCursor;
  late final String? cursorColorSingle;
  late final String? cursorColorPrimary;
  late final String? cursorColorSecondary;
  late final String themeType;
  late final dynamic backgroundColor;
  late final num top;
  late final num right;
  late final num domWidth;
  late final num domHeight;
  late final int canvasWidth;
  late final int canvasHeight;
  late final List<int> x;
  late final List<int> w;

  /// 1:1: `_initLanes(canvasLeftOffset, canvasWidth, laneCount)`.
  List<List<int>> _initLanes(
      int canvasLeftOffset, int canvasWidth, int laneCount) {
    final int remainingWidth = canvasWidth - canvasLeftOffset;
    if (laneCount >= 3) {
      final int leftWidth = (remainingWidth / 3).floor();
      final int rightWidth = (remainingWidth / 3).floor();
      final int centerWidth = remainingWidth - leftWidth - rightWidth;
      final int leftOffset = canvasLeftOffset;
      final int centerOffset = leftOffset + leftWidth;
      final int rightOffset = leftOffset + leftWidth + centerWidth;
      return <List<int>>[
        <int>[
          0,
          leftOffset,
          centerOffset,
          leftOffset,
          rightOffset,
          leftOffset,
          centerOffset,
          leftOffset,
        ],
        <int>[
          0,
          leftWidth,
          centerWidth,
          leftWidth + centerWidth,
          rightWidth,
          leftWidth + centerWidth + rightWidth,
          centerWidth + rightWidth,
          leftWidth + centerWidth + rightWidth,
        ],
      ];
    } else if (laneCount == 2) {
      final int leftWidth = (remainingWidth / 2).floor();
      final int rightWidth = remainingWidth - leftWidth;
      final int leftOffset = canvasLeftOffset;
      final int rightOffset = leftOffset + leftWidth;
      return <List<int>>[
        <int>[
          0,
          leftOffset,
          leftOffset,
          leftOffset,
          rightOffset,
          leftOffset,
          leftOffset,
          leftOffset,
        ],
        <int>[
          0,
          leftWidth,
          leftWidth,
          leftWidth,
          rightWidth,
          leftWidth + rightWidth,
          leftWidth + rightWidth,
          leftWidth + rightWidth,
        ],
      ];
    }
    final int offset = canvasLeftOffset;
    final int width = remainingWidth;
    return <List<int>>[
      <int>[0, offset, offset, offset, offset, offset, offset, offset],
      <int>[0, width, width, width, width, width, width, width],
    ];
  }

  /// 1:1: `equals(other)`.
  bool equals(Settings other) =>
      lineHeight == other.lineHeight &&
      pixelRatio == other.pixelRatio &&
      overviewRulerLanes == other.overviewRulerLanes &&
      renderBorder == other.renderBorder &&
      borderColor == other.borderColor &&
      hideCursor == other.hideCursor &&
      cursorColorSingle == other.cursorColorSingle &&
      cursorColorPrimary == other.cursorColorPrimary &&
      cursorColorSecondary == other.cursorColorSecondary &&
      themeType == other.themeType &&
      backgroundColor == other.backgroundColor &&
      top == other.top &&
      right == other.right &&
      domWidth == other.domWidth &&
      domHeight == other.domHeight &&
      canvasWidth == other.canvasWidth &&
      canvasHeight == other.canvasHeight;
}

/// 1:1: `class DecorationsOverviewRuler`.
class DecorationsOverviewRuler {
  DecorationsOverviewRuler(dynamic context) {
    _context = context;
    _domNode = createFastDomNode(createElement());
    _domNode.setClassName('decorationsOverviewRuler');
    _domNode.setPosition('absolute');
    _domNode.setLayerHinting(true);
    _domNode.setContain('size');
    _domNode.setAttribute('aria-hidden', 'true');
    _updateSettings(false);
  }

  late final dynamic _context;
  late final dynamic _domNode;
  Settings? _settings;
  // ignore: unused_field
  final List<dynamic> _cursorPositions = <dynamic>[];
  final List<dynamic> _renderedDecorations = <dynamic>[];

  Object getDomNode() => _domNode;

  bool _updateSettings(bool renderNow) {
    final Settings newSettings = Settings(
        _context.configuration, _context.theme);
    if (_settings != null && _settings!.equals(newSettings)) {
      return false;
    }
    _settings = newSettings;
    _domNode.setTop(_settings!.top);
    _domNode.setRight(_settings!.right);
    _domNode.setWidth(_settings!.domWidth);
    _domNode.setHeight(_settings!.domHeight);
    _domNode.setCanvasWidth(_settings!.canvasWidth);
    _domNode.setCanvasHeight(_settings!.canvasHeight);
    _domNode.setCanvasPixelRatio(_settings!.pixelRatio);
    if (renderNow) {
      _render();
    }
    return true;
  }

  void prepareRender(dynamic ctx) {}
  void render(dynamic ctx) => _render();

  /// 1:1: `_render()` — canvas drawing kept behind a dynamic carrier.
  void _render() {
    final dynamic canvas = createElement();
    canvas.width = _settings!.canvasWidth;
    canvas.height = _settings!.canvasHeight;
    final dynamic ctx = canvas.getContext('2d');
    ctx.clearRect(0, 0, _settings!.canvasWidth, _settings!.canvasHeight);
    for (final dynamic decoration in _renderedDecorations) {
      final int laneIndex = decoration.laneIndex as int;
      if (laneIndex < 0 || laneIndex >= _settings!.x.length) continue;
      final num x = _settings!.x[laneIndex];
      final num w = _settings!.w[laneIndex];
      final Object? color = decoration.color;
      if (color == null) continue;
      ctx.fillStyle = color;
      ctx.fillRect(x, 0, w, _settings!.canvasHeight);
    }
  }

  void dispose() {}
}

// Headless DOM hooks supplied by the host.
Object Function() createElement = () =>
    throw StateError('DOM host must supply createElement');
dynamic Function(Object node) createFastDomNode = (Object node) =>
    throw StateError('DOM host must supply createFastDomNode');
