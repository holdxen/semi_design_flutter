// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/glyph_margin/glyphMargin.ts
// (515 lines). Translated 1:1. Do not refactor.
// Adaptations: DOM nodes, ViewContext/RenderingContext and widget contracts
// are dynamic carriers; view-layer base classes are mirrored with minimal
// callbacks so the decoration dedup logic can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show ArrayQueue;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/model.dart' show GlyphMarginLane;

/// 1:1: `class DecorationToRender`.
class DecorationToRender {
  DecorationToRender(this.startLineNumber, this.endLineNumber, this.className,
      this.tooltip, int? zIndex)
      : zIndex = zIndex ?? 0;

  final int startLineNumber;
  final int endLineNumber;
  final String className;
  final String? tooltip;
  final int zIndex;
}

/// 1:1: `class LineDecorationToRender`.
class LineDecorationToRender {
  LineDecorationToRender(this.className, this.zIndex, this.tooltip);

  final String className;
  final int zIndex;
  final String? tooltip;
}

/// 1:1: `class VisibleLineDecorationsToRender`.
class VisibleLineDecorationsToRender {
  final List<LineDecorationToRender> _decorations =
      <LineDecorationToRender>[];

  void add(LineDecorationToRender decoration) => _decorations.add(decoration);

  List<LineDecorationToRender> getDecorations() => _decorations;
}

/// 1:1: `abstract class DedupOverlay`.
class DedupOverlay {
  /// 1:1: `_render(visibleStartLineNumber, visibleEndLineNumber, decorations)`.
  List<VisibleLineDecorationsToRender> renderLines(int visibleStartLineNumber,
      int visibleEndLineNumber, List<DecorationToRender> decorations) {
    final List<VisibleLineDecorationsToRender> output =
        <VisibleLineDecorationsToRender>[];
    for (int lineNumber = visibleStartLineNumber;
        lineNumber <= visibleEndLineNumber;
        lineNumber++) {
      output.add(VisibleLineDecorationsToRender());
    }
    if (decorations.isEmpty) {
      return output;
    }

    decorations.sort((DecorationToRender a, DecorationToRender b) {
      if (a.className == b.className) {
        if (a.startLineNumber == b.startLineNumber) {
          return a.endLineNumber - b.endLineNumber;
        }
        return a.startLineNumber - b.startLineNumber;
      }
      return a.className.compareTo(b.className) < 0 ? -1 : 1;
    });

    String? prevClassName;
    int prevEndLineIndex = 0;
    for (final DecorationToRender d in decorations) {
      final String className = d.className;
      final int zIndex = d.zIndex;
      int startLineIndex =
          (d.startLineNumber > visibleStartLineNumber
                  ? d.startLineNumber
                  : visibleStartLineNumber) -
              visibleStartLineNumber;
      final int endLineIndex =
          (d.endLineNumber < visibleEndLineNumber
                  ? d.endLineNumber
                  : visibleEndLineNumber) -
              visibleStartLineNumber;

      if (prevClassName == className) {
        startLineIndex =
            prevEndLineIndex + 1 > startLineIndex
                ? prevEndLineIndex + 1
                : startLineIndex;
        prevEndLineIndex =
            prevEndLineIndex > endLineIndex ? prevEndLineIndex : endLineIndex;
      } else {
        prevClassName = className;
        prevEndLineIndex = endLineIndex;
      }

      for (int lineIndex = startLineIndex;
          lineIndex <= prevEndLineIndex;
          lineIndex++) {
        output[lineIndex].add(
            LineDecorationToRender(className, zIndex, d.tooltip));
      }
    }
    return output;
  }
}


/// 1:1: `const enum GlyphRenderRequestType`.
class GlyphRenderRequestType {
  static const int Decoration = 0;
  static const int Widget = 1;
  const GlyphRenderRequestType._();
}

class _DecorationRequest {
  _DecorationRequest(this.lineNumber, this.laneIndex, this.zIndex, this.className);
  final int lineNumber;
  final int laneIndex;
  final int zIndex;
  final String className;
  int get type => GlyphRenderRequestType.Decoration;
  Object accept(String combined) => <String, Object?>{
        'lineNumber': lineNumber,
        'laneIndex': laneIndex,
        'combinedClassName': combined,
      };
}

class _WidgetRequest {
  _WidgetRequest(this.lineNumber, this.laneIndex, this.zIndex, this.widget);
  final int lineNumber;
  final int laneIndex;
  final int zIndex;
  final Map<String, Object?> widget;
  int get type => GlyphRenderRequestType.Widget;
}

/// 1:1: `class GlyphMarginWidgets`.
class GlyphMarginWidgets {
  GlyphMarginWidgets(dynamic context) {
    _context = context;
    final dynamic options = context.configuration.options;
    final dynamic layoutInfo = options.get('layoutInfo');
    domNode = createFastDomNode(createElement());
    domNode.setClassName('glyph-margin-widgets');
    domNode.setPosition('absolute');
    domNode.setTop(0);
    _lineHeight = options.get('lineHeight') as num;
    _glyphMargin = options.get('glyphMargin') as bool;
    _glyphMarginLeft = layoutInfo.glyphMarginLeft as num;
    _glyphMarginWidth = layoutInfo.glyphMarginWidth as num;
    _glyphMarginDecorationLaneCount =
        layoutInfo.glyphMarginDecorationLaneCount as int;
  }

  late final dynamic _context;
  late final dynamic domNode;
  // ignore: unused_field
  num _lineHeight = 0;
  bool _glyphMargin = false;
  // ignore: unused_field
  num _glyphMarginLeft = 0;
  num _glyphMarginWidth = 0;
  int _glyphMarginDecorationLaneCount = 1;
  final List<dynamic> _managedDomNodes = <dynamic>[];
  final List<dynamic> _decorationGlyphsToRender = <dynamic>[];
  final Map<String, dynamic> _widgets = <String, dynamic>{};

  void dispose() {
    _managedDomNodes.clear();
    _decorationGlyphsToRender.clear();
    _widgets.clear();
  }

  List<dynamic> getWidgets() => _widgets.values.toList();

  bool onConfigurationChanged(dynamic e) {
    final dynamic options = _context.configuration.options;
    final dynamic layoutInfo = options.get('layoutInfo');
    _lineHeight = options.get('lineHeight') as num;
    _glyphMargin = options.get('glyphMargin') as bool;
    _glyphMarginLeft = layoutInfo.glyphMarginLeft as num;
    _glyphMarginWidth = layoutInfo.glyphMarginWidth as num;
    _glyphMarginDecorationLaneCount =
        layoutInfo.glyphMarginDecorationLaneCount as int;
    return true;
  }

  bool onDecorationsChanged(dynamic e) => true;
  bool onFlushed(dynamic e) => true;
  bool onLinesChanged(dynamic e) => true;
  bool onLinesDeleted(dynamic e) => true;
  bool onLinesInserted(dynamic e) => true;
  bool onScrollChanged(dynamic e) => e.scrollTopChanged as bool;
  bool onZonesChanged(dynamic e) => true;

  /// 1:1: `addWidget(widget)`.
  void addWidget(dynamic widget) {
    final dynamic node = createFastDomNode(widget.getDomNode());
    _widgets[widget.getId() as String] = <String, Object?>{
      'widget': widget,
      'preference': widget.getPosition(),
      'domNode': node,
      'renderInfo': null,
    };
    node.setPosition('absolute');
    node.setDisplay('none');
    node.setAttribute('widgetId', widget.getId());
    domNode.appendChild(node);
  }

  /// 1:1: `setWidgetPosition(widget, preference)`.
  bool setWidgetPosition(dynamic widget, dynamic preference) {
    final Map<String, Object?> myWidget =
        _widgets[widget.getId() as String] as Map<String, Object?>;
    final dynamic old = myWidget['preference'];
    if (old.lane == preference.lane &&
        old.zIndex == preference.zIndex &&
        Range.equalsRangeStatic(old.range as IRange?, preference.range as IRange?)) {
      return false;
    }
    myWidget['preference'] = preference;
    return true;
  }

  /// 1:1: `removeWidget(widget)`.
  void removeWidget(dynamic widget) {
    final String id = widget.getId() as String;
    if (_widgets.containsKey(id)) {
      _widgets.remove(id);
    }
  }

  /// 1:1: `prepareRender(ctx)` — collects and ranks glyph render requests.
  void prepareRender(dynamic ctx) {
    if (!_glyphMargin) {
      _decorationGlyphsToRender.clear();
      return;
    }
    for (final dynamic widget in _widgets.values) {
      widget['renderInfo'] = null;
    }
    final int visibleStartLineNumber = ctx.visibleRange.startLineNumber as int;
    final int visibleEndLineNumber = ctx.visibleRange.endLineNumber as int;
    final List<dynamic> requests = <dynamic>[];

    for (final dynamic d in (ctx.getDecorationsInViewport() as List<dynamic>)) {
      final String? glyphMarginClassName = d.options.glyphMarginClassName as String?;
      if (glyphMarginClassName == null) continue;
      final int start = d.range.startLineNumber > visibleStartLineNumber
          ? d.range.startLineNumber as int
          : visibleStartLineNumber;
      final int end = d.range.endLineNumber < visibleEndLineNumber
          ? d.range.endLineNumber as int
          : visibleEndLineNumber;
      final int lane = d.options.glyphMargin?.position ?? GlyphMarginLane.Center;
      final int zIndex = d.options.zIndex ?? 0;
      for (int lineNumber = start; lineNumber <= end; lineNumber++) {
        final dynamic modelPosition = _context.viewModel.coordinatesConverter
            .convertViewPositionToModelPosition(Position(lineNumber, 0));
        final List<dynamic> lanes = _context.viewModel.glyphLanes
            .getLanesAtLine(modelPosition.lineNumber) as List<dynamic>;
        final int laneIndex = lanes.indexOf(lane);
        requests.add(_DecorationRequest(lineNumber, laneIndex, zIndex, glyphMarginClassName));
      }
    }

    for (final dynamic widget in _widgets.values) {
      final dynamic preference = widget['preference'];
      final dynamic viewRange = _context.viewModel.coordinatesConverter
          .convertModelRangeToViewRange(Range.lift(preference.range as IRange?));
      final int startLineNumber = viewRange.startLineNumber as int;
      final int endLineNumber = viewRange.endLineNumber as int;
      if (startLineNumber == 0 ||
          endLineNumber == 0 ||
          endLineNumber < visibleStartLineNumber ||
          startLineNumber > visibleEndLineNumber) {
        continue;
      }
      final int widgetLineNumber =
          startLineNumber > visibleStartLineNumber ? startLineNumber : visibleStartLineNumber;
      final dynamic modelPosition = _context.viewModel.coordinatesConverter
          .convertViewPositionToModelPosition(Position(widgetLineNumber, 0));
      final List<dynamic> lanes = _context.viewModel.glyphLanes
          .getLanesAtLine(modelPosition.lineNumber) as List<dynamic>;
      requests.add(_WidgetRequest(widgetLineNumber, lanes.indexOf(preference.lane),
          preference.zIndex as int, widget));
    }

    requests.sort((dynamic a, dynamic b) {
      if (a.lineNumber == b.lineNumber) {
        if (a.laneIndex == b.laneIndex) {
          if (a.zIndex == b.zIndex) {
            if (b.type == a.type) {
              if (a.type == GlyphRenderRequestType.Decoration) {
                return (a.className as String).compareTo(b.className as String);
              }
              return 0;
            }
            return b.type - a.type;
          }
          return b.zIndex - a.zIndex;
        }
        return a.laneIndex - b.laneIndex;
      }
      return a.lineNumber - b.lineNumber;
    });

    _decorationGlyphsToRender.clear();
    final ArrayQueue<dynamic> queue = ArrayQueue<dynamic>(requests);
    while (queue.length > 0) {
      final dynamic first = queue.peek();
      if (first == null) break;
      final List<dynamic>? atLocation = queue.takeWhile((dynamic el) =>
          el.lineNumber == first.lineNumber && el.laneIndex == first.laneIndex);
      if (atLocation == null || atLocation.isEmpty) break;
      final dynamic winner = atLocation.first;
      if (winner.type == GlyphRenderRequestType.Decoration) {
        final List<String> classNames = <String>[];
        for (final dynamic request in atLocation) {
          if (request.zIndex != winner.zIndex || request.type != winner.type) break;
          if (classNames.isEmpty || classNames.last != request.className) {
            classNames.add(request.className as String);
          }
        }
        _decorationGlyphsToRender.add(winner.accept(classNames.join(' ')));
      } else {
        winner.widget['renderInfo'] = <String, Object?>{
          'lineNumber': winner.lineNumber,
          'laneIndex': winner.laneIndex,
        };
      }
    }
  }

  /// 1:1: `render(ctx)` (headless geometry only).
  void render(dynamic ctx) {
    if (!_glyphMargin) {
      for (final dynamic widget in _widgets.values) {
        widget['domNode'].setDisplay('none');
      }
      while (_managedDomNodes.isNotEmpty) {
        _managedDomNodes.removeLast();
      }
      return;
    }
    final num width = (_glyphMarginWidth / _glyphMarginDecorationLaneCount).round();
    for (final dynamic widget in _widgets.values) {
      final dynamic info = widget['renderInfo'];
      if (info == null) {
        widget['domNode'].setDisplay('none');
      } else {
        widget['domNode'].setDisplay('block');
        widget['domNode'].setWidth(width);
      }
    }
  }
}

// Minimal headless DOM hooks provided by the host.
Object Function() createElement = () =>
    throw StateError('DOM host must supply createElement');

dynamic Function(Object node) createFastDomNode = (Object node) =>
    throw StateError('DOM host must supply createFastDomNode');
