// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/browser/view/
//   inlineEdits/utils/utils.ts @bfbf12b (448 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * Pure helpers (`getContentRenderWidth`, `classNames`, `createReindentEdit`,
//     `PathBuilder`, `createRectangle`, `applyEditToModifiedRangeMappings`,
//     `UniqueUriGenerator`) are fully typed and unit-tested against the real TS.
//   * `ObservableCodeEditor` / `ICodeEditor` / `ITextModel` / `DomElement` and
//     the platform/DOM services are consumed as `dynamic` handles (matching the
//     rest of the view layer), so the module wires up without the full browser
//     object graph.
//   * `derived({name}, fn)` → `derived<T, void>((reader) => fn(reader))`;
//     debug names are devtools-only labels and are dropped.
//   * `Math.min(...)` → `_minAll`; `Math.max` → `math.max`.
//   * TS union argument types (`number | {…}`) → `Object?` with runtime
//     discrimination (see [createRectangle]).
//   * `ResizeObserver` is browser-only; `observeElementPosition` uses an
//     injectable [resizeObserverFactory] test seam (default: no observer).
//   * `MenuEntryActionViewItem` is an env-carried carrier in the port (it has no
//     DOM view-item base), so [StatusBarViewItem] is modelled as a standalone
//     carrier over dynamic handles; its `updateLabel`/`updateTooltip` control
//     flow is preserved.
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../../../../../../../base/browser/dom.dart'
    show DomElement, IDomNodePagePosition, getDomNodePagePosition;
import '../../../../../../../base/common/arrays.dart' show numberComparator;
import '../../../../../../../base/common/arrays_find.dart' show findFirstMin;
import '../../../../../../../base/common/char_code.dart' show CharCode;
import '../../../../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, toDisposable;
import '../../../../../../../base/common/observable_internal/observables/derived.dart'
    show DerivedOpts;
import '../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        derived,
        derivedObservableWithCache,
        derivedOpts,
        observableSignalFromEvent,
        observableValue,
        transaction;
import '../../../../../../../base/common/strings.dart' show splitLines;
import '../../../../../../../base/common/uri.dart' show URI, UriComponents;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../../common/core/2d/point.dart' show Point;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/2d/size.dart' show Size2D;
import '../../../../../../common/core/edits/text_edit.dart'
    show TextEdit, TextReplacement;
import '../../../../../../common/core/position.dart' show Position;
import '../../../../../../common/core/range.dart' show Range;
import '../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../../common/diff/range_mapping.dart' show RangeMapping;
import '../../../../../../common/model/text_model.dart' show indentOfLine;

/// JS truthiness helper (`value || …`).
bool _truthy(Object? value) =>
    value != null && value != false && value != '' && value != 0;

num _minAll(Iterable<num> values, [num fallback = double.infinity]) {
  num? result;
  for (final num v in values) {
    result = result == null ? v : math.min(result, v);
  }
  return result ?? fallback;
}

/// Test seam for the browser-only `ResizeObserver` used by
/// [observeElementPosition]. When null, no observer is created (positions stay
/// at their initial values).
Object? Function(void Function() callback)? resizeObserverFactory;

/// 1:1: `maxContentWidthInRange`.
num maxContentWidthInRange(
    ObservableCodeEditor editor, LineRange range, IReader? reader) {
  final dynamic model = editor.model.read(reader);
  if (model == null) {
    return 0;
  }
  num maxContentWidth = 0;

  for (int i = range.startLineNumber; i < range.endLineNumberExclusive; i++) {
    final num lineContentWidth = editor.getWidthOfLine(i, reader);
    maxContentWidth = math.max(maxContentWidth, lineContentWidth);
  }
  final List<String> lines = range
      .mapToLineArray((int l) => model.getLineContent(l) as String);

  if (maxContentWidth < 5 &&
      lines.any((String l) => l.isNotEmpty) &&
      (model.uri.scheme as String) != 'file') {
    // TS `console.log('unexpected width')` — intentionally dropped in the port.
  }
  return maxContentWidth;
}

/// 1:1: `getContentSizeOfLines`.
List<Size2D> getContentSizeOfLines(
    ObservableCodeEditor editor, LineRange range, IReader? reader) {
  observableSignalFromEvent(editor, editor.editor.onDidChangeLineHeight)
      .read(reader);

  final dynamic model = editor.model.read(reader);
  if (model == null) {
    throw BugIndicatingError('Model is required');
  }

  final List<Size2D> sizes = <Size2D>[];

  for (int i = range.startLineNumber; i < range.endLineNumberExclusive; i++) {
    num lineContentWidth = editor.getWidthOfLine(i, reader);
    if (lineContentWidth == -1) {
      // approximation
      final int column = model.getLineMaxColumn(i) as int;
      final dynamic fontInfo =
          (editor.editor as dynamic).getOption(EditorOption.fontInfo);
      final num typicalHalfwidthCharacterWidth =
          fontInfo.typicalHalfwidthCharacterWidth as num;
      final num approximation = column * typicalHalfwidthCharacterWidth;
      lineContentWidth = approximation;
    }

    final int height = (editor.editor as dynamic)
        .getLineHeightForPosition(Position(i, 1)) as int;
    sizes.add(Size2D(lineContentWidth, height));
  }

  return sizes;
}

/// 1:1: `getOffsetForPos`.
num getOffsetForPos(ObservableCodeEditor editor, Position pos, IReader reader) {
  editor.layoutInfo.read(reader);
  editor.value.read(reader);

  final dynamic model = editor.model.read(reader);
  if (model == null) {
    return 0;
  }

  editor.scrollTop.read(reader);
  final int lineContentWidth = (editor.editor as dynamic)
      .getOffsetForColumn(pos.lineNumber, pos.column) as int;

  return lineContentWidth;
}

/// 1:1: `getPrefixTrim`.
Map<String, num> getPrefixTrim(
  List<Range> diffRanges,
  LineRange originalLinesRange,
  List<String> modifiedLines,
  dynamic editor, [
  IReader? reader,
]) {
  final dynamic textModel = editor.getModel();
  if (textModel == null) {
    return <String, num>{'prefixTrim': 0, 'prefixLeftOffset': 0};
  }

  final List<num> replacementStart = diffRanges
      .map((Range r) => r.isSingleLine() ? r.startColumn - 1 : 0)
      .toList();
  final List<int> originalIndents = originalLinesRange.mapToLineArray(
      (int line) => indentOfLine(textModel.getLineContent(line) as String));
  final List<int> modifiedIndents = modifiedLines
      .where((String line) => line != '')
      .map((String line) => indentOfLine(line))
      .toList();
  final num prefixTrim = _minAll(<num>[
    ...replacementStart,
    ...originalIndents,
    ...modifiedIndents,
  ]);

  num prefixLeftOffset;
  final int startLineIndent = textModel
      .getLineIndentColumn(originalLinesRange.startLineNumber) as int;
  if (startLineIndent >= prefixTrim + 1) {
    // We can use the editor to get the offset.
    observableCodeEditor(editor as ICodeEditorForObservableCodeEditor)
        .scrollTop
        .read(reader); // getOffsetForColumn requires the line to be visible.
    prefixLeftOffset = editor.getOffsetForColumn(
        originalLinesRange.startLineNumber, (prefixTrim + 1).toInt()) as num;
  } else if (modifiedLines.isNotEmpty) {
    // Content is not in the editor, we can use the content width to calculate
    // the offset.
    prefixLeftOffset = getContentRenderWidth(
        modifiedLines[0].substring(0, prefixTrim.toInt()), editor, textModel);
  } else {
    // unable to approximate the offset
    return <String, num>{'prefixTrim': 0, 'prefixLeftOffset': 0};
  }

  return <String, num>{'prefixTrim': prefixTrim, 'prefixLeftOffset': prefixLeftOffset};
}

/// 1:1: `getContentRenderWidth`.
num getContentRenderWidth(String content, dynamic editor, dynamic textModel) {
  final dynamic fontInfo = editor.getOption(EditorOption.fontInfo);
  final num w = fontInfo.typicalHalfwidthCharacterWidth as num;
  final num tabSize = (textModel.getOptions().tabSize as int) * w.toInt();

  final int numTabs = content.split('\t').length - 1;
  final int numNoneTabs = content.length - numTabs;
  return numNoneTabs * w + numTabs * tabSize;
}

/// 1:1: `getEditorValidOverlayRect`.
IObservable<Rect> getEditorValidOverlayRect(ObservableCodeEditor editor) {
  final IObservable<num> contentLeft = editor.layoutInfoContentLeft;

  final IObservable<num> width = derived<num, void>((IReader r) {
    final bool hasMinimapOnTheRight =
        editor.layoutInfoMinimap.read(r).minimapLeft != 0;
    final num editorWidth = math.max(
        0, editor.layoutInfoWidth.read(r) - contentLeft.read(r));

    if (hasMinimapOnTheRight) {
      final num minimapAndScrollbarWidth =
          editor.layoutInfoMinimap.read(r).minimapWidth +
              editor.layoutInfoVerticalScrollbarWidth.read(r);
      return math.max(0, editorWidth - minimapAndScrollbarWidth);
    }

    return editorWidth;
  });

  final IObservable<num> height = derived<num, void>(
      (IReader r) => editor.layoutInfoHeight.read(r) + editor.contentHeight.read(r));

  return derived<Rect, void>((IReader r) => Rect.fromLeftTopWidthHeight(
      contentLeft.read(r), 0, width.read(r), height.read(r)));
}

/// 1:1: `StatusBarViewItem extends MenuEntryActionViewItem`.
///
/// Adaptation: the port's `MenuEntryActionViewItem` is an env-carried carrier
/// without a DOM view-item base, so this subclass is a standalone carrier over
/// dynamic handles. Control flow of `updateLabel`/`updateTooltip` is preserved;
/// DOM label construction goes through the injected [hFactory] /
/// [keybindingLabelFactory].
class StatusBarViewItem {
  StatusBarViewItem({
    required this.action,
    required this.keybindingService,
    required this.contextKeyService,
    this.label,
    Object? Function(String selector)? hFactory,
    this.keybindingLabelFactory,
    void Function(Object? disposable)? onRegister,
    void Function()? baseUpdateLabel,
  })  : _hFactory = hFactory,
        _baseUpdateLabel = baseUpdateLabel {
    _updateLabelListener = (contextKeyService as dynamic)
        .onDidChangeContext((dynamic _) => updateLabel());
    onRegister?.call(_updateLabelListener);
  }

  final Object action;
  final Object? keybindingService;
  final Object? contextKeyService;
  dynamic label;
  final Object? Function(String selector)? _hFactory;
  final dynamic keybindingLabelFactory;
  final void Function()? _baseUpdateLabel;
  Object? _updateLabelListener;

  /// 1:1: `updateLabel()`.
  void updateLabel() {
    final dynamic kb = (keybindingService as dynamic)?.lookupKeybinding(
        (action as dynamic).id, contextKeyService, true);
    if (kb == null) {
      _baseUpdateLabel?.call();
      return;
    }
    if (label != null) {
      final dynamic div = _hFactory?.call('div.keybinding');
      if (div != null && keybindingLabelFactory != null) {
        final dynamic keybindingLabel = (keybindingLabelFactory as dynamic)(
            (div as dynamic).root);
        (keybindingLabel as dynamic).set(kb);
        final dynamic labelDyn = label;
        labelDyn.textContent = (action as dynamic).label;
        labelDyn.appendChild((div as dynamic).root);
        (labelDyn.classList as dynamic).add('inlineSuggestionStatusBarItemLabel');
      }
    }
  }

  /// 1:1: `updateTooltip()` — NOOP, disable tooltip.
  void updateTooltip() {}
}

/// 1:1: `UniqueUriGenerator`.
class UniqueUriGenerator {
  UniqueUriGenerator(this.scheme);

  static int _modelId = 0;

  final String scheme;

  URI getUniqueUri() {
    return URI.from(UriComponents(
      scheme: scheme,
      path: DateTime.now().toString() + (_modelId++).toString(),
    ));
  }
}

/// 1:1: `applyEditToModifiedRangeMappings`.
List<RangeMapping> applyEditToModifiedRangeMappings(
    List<RangeMapping> rangeMapping, TextEdit edit) {
  final List<RangeMapping> updatedMappings = <RangeMapping>[];
  for (final RangeMapping m in rangeMapping) {
    final Range updatedRange = edit.mapRange(m.modifiedRange);
    updatedMappings.add(RangeMapping(m.originalRange, updatedRange));
  }
  return updatedMappings;
}

/// 1:1: `classNames`.
String classNames(List<Object?> classes) =>
    classes.whereType<String>().join(' ');

Range offsetRangeToRange(OffsetRange columnOffsetRange, Position startPos) {
  return Range(
    startPos.lineNumber,
    startPos.column + columnOffsetRange.start,
    startPos.lineNumber,
    startPos.column + columnOffsetRange.endExclusive,
  );
}

/// 1:1: `getIndentationSize`.
int getIndentationSize(String line, int tabSize) {
  int currentSize = 0;
  for (int i = 0, len = line.length; i < len; i++) {
    final int c = line.codeUnitAt(i);
    if (c == CharCode.Tab) {
      currentSize += tabSize;
    } else if (c == CharCode.Space) {
      currentSize++;
    } else {
      break;
    }
  }
  // if currentSize % tabSize !== 0, then there are spaces which are not part of
  // the indentation.
  return currentSize - (currentSize % tabSize);
}

/// 1:1: `indentSizeToIndentLength`.
int indentSizeToIndentLength(String line, int indentSize, int tabSize) {
  int remainingSize = indentSize - (indentSize % tabSize);
  int i = 0;
  for (; i < line.length; i++) {
    if (remainingSize == 0) {
      break;
    }
    final int c = line.codeUnitAt(i);
    if (c == CharCode.Tab) {
      remainingSize -= tabSize;
    } else if (c == CharCode.Space) {
      remainingSize--;
    } else {
      throw BugIndicatingError(
          'Unexpected character found while calculating indent length');
    }
  }
  return i;
}

/// 1:1: `createReindentEdit`.
TextEdit createReindentEdit(String text, LineRange range, int tabSize) {
  final List<String> newLines = splitLines(text);
  final List<TextReplacement> edits = <TextReplacement>[];
  final int minIndentSize = findFirstMin<int>(
      range.mapToLineArray(
          (int l) => getIndentationSize(newLines[l - 1], tabSize)),
      numberComparator)!;
  range.forEach((int lineNumber) {
    final int indentLength = indentSizeToIndentLength(
        newLines[lineNumber - 1], minIndentSize, tabSize);
    edits.add(TextReplacement(
        offsetRangeToRange(OffsetRange(0, indentLength), Position(lineNumber, 1)),
        ''));
  });
  return TextEdit(edits);
}

/// Formats a number like JavaScript's `String(number)` (`13`, not `13.0`).
String _jsNum(num v) =>
    v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

/// 1:1: `class PathBuilder`.
class PathBuilder {
  String _data = '';

  PathBuilder moveTo(Point point) {
    _data += 'M ${_jsNum(point.x)} ${_jsNum(point.y)} ';
    return this;
  }

  PathBuilder lineTo(Point point) {
    _data += 'L ${_jsNum(point.x)} ${_jsNum(point.y)} ';
    return this;
  }

  PathBuilder curveTo(Point cp, Point to) {
    _data += 'Q ${_jsNum(cp.x)} ${_jsNum(cp.y)} ${_jsNum(to.x)} ${_jsNum(to.y)} ';
    return this;
  }

  PathBuilder curveTo2(Point cp1, Point cp2, Point to) {
    _data +=
        'C ${_jsNum(cp1.x)} ${_jsNum(cp1.y)} ${_jsNum(cp2.x)} ${_jsNum(cp2.y)} ${_jsNum(to.x)} ${_jsNum(to.y)} ';
    return this;
  }

  String build() => _data;
}

/// Padding / border-radius carriers for [createRectangle].
class RectanglePadding {
  const RectanglePadding(this.top, this.right, this.bottom, this.left);
  final num top;
  final num right;
  final num bottom;
  final num left;
}

class RectangleBorderRadius {
  const RectangleBorderRadius(
      this.topLeft, this.topRight, this.bottomLeft, this.bottomRight);
  final num topLeft;
  final num topRight;
  final num bottomLeft;
  final num bottomRight;
}

/// 1:1: `createRectangle(layout, padding, borderRadius, options?)`.
String createRectangle(
  Map<String, Object?> layout,
  Object? padding,
  Object? borderRadius, [
  Map<String, bool> options = const <String, bool>{},
]) {
  final Point topLeftInner = layout['topLeft']! as Point;
  final num width = layout['width']! as num;
  final num height = layout['height']! as num;
  final Point topRightInner = topLeftInner.deltaX(width);
  final Point bottomLeftInner = topLeftInner.deltaY(height);
  final Point bottomRightInner = bottomLeftInner.deltaX(width);

  // padding
  final num paddingTop;
  final num paddingBottom;
  final num paddingLeft;
  final num paddingRight;
  if (padding is num) {
    paddingTop = padding;
    paddingBottom = padding;
    paddingLeft = padding;
    paddingRight = padding;
  } else {
    final RectanglePadding p = padding as RectanglePadding;
    paddingTop = p.top;
    paddingBottom = p.bottom;
    paddingLeft = p.left;
    paddingRight = p.right;
  }

  // corner radius
  final num radiusTL;
  final num radiusTR;
  final num radiusBL;
  final num radiusBR;
  if (borderRadius is num) {
    radiusTL = borderRadius;
    radiusTR = borderRadius;
    radiusBL = borderRadius;
    radiusBR = borderRadius;
  } else {
    final RectangleBorderRadius b = borderRadius as RectangleBorderRadius;
    radiusTL = b.topLeft;
    radiusTR = b.topRight;
    radiusBL = b.bottomLeft;
    radiusBR = b.bottomRight;
  }

  final num totalHeight = height + paddingTop + paddingBottom;
  final num totalWidth = width + paddingLeft + paddingRight;

  // The path is drawn from bottom left at the end of the rounded corner in a
  // clockwise direction.
  final Point topLeft =
      topLeftInner.deltaX(-paddingLeft).deltaY(-paddingTop);
  final Point topRight = topRightInner.deltaX(paddingRight).deltaY(-paddingTop);
  final Point topLeftBefore =
      topLeft.deltaY(math.min(radiusTL, totalHeight / 2));
  final Point topLeftAfter =
      topLeft.deltaX(math.min(radiusTL, totalWidth / 2));
  final Point topRightBefore =
      topRight.deltaX(-math.min(radiusTR, totalWidth / 2));
  final Point topRightAfter =
      topRight.deltaY(math.min(radiusTR, totalHeight / 2));

  final Point bottomLeft =
      bottomLeftInner.deltaX(-paddingLeft).deltaY(paddingBottom);
  final Point bottomRight =
      bottomRightInner.deltaX(paddingRight).deltaY(paddingBottom);
  final Point bottomLeftBefore =
      bottomLeft.deltaX(math.min(radiusBL, totalWidth / 2));
  final Point bottomLeftAfter =
      bottomLeft.deltaY(-math.min(radiusBL, totalHeight / 2));
  final Point bottomRightBefore =
      bottomRight.deltaY(-math.min(radiusBR, totalHeight / 2));
  final Point bottomRightAfter =
      bottomRight.deltaX(-math.min(radiusBR, totalWidth / 2));

  final PathBuilder path = PathBuilder();

  final bool hideLeft = options['hideLeft'] ?? false;
  final bool hideRight = options['hideRight'] ?? false;
  final bool hideTop = options['hideTop'] ?? false;
  final bool hideBottom = options['hideBottom'] ?? false;

  if (!hideLeft) {
    path.moveTo(bottomLeftAfter).lineTo(topLeftBefore);
  }

  if (!hideLeft && !hideTop) {
    path.curveTo(topLeft, topLeftAfter);
  } else {
    path.moveTo(topLeftAfter);
  }

  if (!hideTop) {
    path.lineTo(topRightBefore);
  }

  if (!hideTop && !hideRight) {
    path.curveTo(topRight, topRightAfter);
  } else {
    path.moveTo(topRightAfter);
  }

  if (!hideRight) {
    path.lineTo(bottomRightBefore);
  }

  if (!hideRight && !hideBottom) {
    path.curveTo(bottomRight, bottomRightAfter);
  } else {
    path.moveTo(bottomRightAfter);
  }

  if (!hideBottom) {
    path.lineTo(bottomLeftBefore);
  }

  if (!hideBottom && !hideLeft) {
    path.curveTo(bottomLeft, bottomLeftAfter);
  } else {
    path.moveTo(bottomLeftAfter);
  }

  return path.build();
}

/// 1:1: `mapOutFalsy`.
///
/// TS's generic `RemoveFalsy<T>` / `Falsy<T>` union is carried as `Object?`:
/// the result is either the falsy value itself or an `IObservable` of the
/// non-falsy value.
IObservable<Object?> mapOutFalsy(IObservable<Object?> obs) {
  final IObservable<Object?> nonUndefinedObs = derivedObservableWithCache<Object?>(
      obs, (IReader reader, Object? lastValue) {
    final Object? v = obs.read(reader);
    return _truthy(v) ? v : lastValue;
  });

  return derivedOpts<Object?>(
    DerivedOpts<Object?>(
        debugName: () => '${obs.debugName}.mapOutFalsy'),
    (IReader reader) {
      nonUndefinedObs.read(reader);
      final Object? val = obs.read(reader);
      if (!_truthy(val)) {
        return val; // Falsy
      }

      return nonUndefinedObs;
    },
  );
}

/// 1:1: `observeElementPosition`.
Map<String, IObservable<num>> observeElementPosition(
    dynamic element, DisposableStore store) {
  final IDomNodePagePosition topLeft =
      getDomNodePagePosition(element as DomElement);
  final IObservable<num> top = observableValue<num, void>('top', topLeft.top);
  final IObservable<num> left =
      observableValue<num, void>('left', topLeft.left);

  final Object? Function(void Function())? factory = resizeObserverFactory;
  if (factory != null) {
    final Object? resizeObserver = factory(() {
      transaction((dynamic tx) {
        final IDomNodePagePosition tl =
            getDomNodePagePosition(element);
        (top as dynamic).set(tl.top, tx, null);
        (left as dynamic).set(tl.left, tx, null);
      });
    });
    store.add(toDisposable(() => (resizeObserver as dynamic).disconnect()));
  }

  return <String, IObservable<num>>{
    'top': top,
    'left': left,
  };
}

/// 1:1: `rectToProps`.
Map<String, IObservable<num?>> rectToProps(
    Rect? Function(IReader reader) fn) {
  IObservable<num?> d(String name, num? Function(Rect rect) pick) =>
      derivedOpts<num?>(
        DerivedOpts<num?>(debugName: () => name),
        (IReader reader) {
          final Rect? val = fn(reader);
          if (val == null) {
            return null;
          }
          return pick(val);
        },
      );

  return <String, IObservable<num?>>{
    'left': d('editor.validOverlay.left', (Rect v) => v.left),
    'top': d('editor.validOverlay.top', (Rect v) => v.top),
    'width': d('editor.validOverlay.width', (Rect v) => v.width),
    'height': d('editor.validOverlay.height', (Rect v) => v.height),
  };
}

/// 1:1: `observeEditorBoundingClientRect`.
IObservable<Object?> observeEditorBoundingClientRect(
    dynamic editor, DisposableStore store) {
  final dynamic dom = editor.getContainerDomNode();
  final IObservable<Object?> initialDomRect = observableValue<Object?, void>(
      'domRect', (dom as dynamic).getBoundingClientRect());
  store.add((editor as dynamic).onDidLayoutChange((dynamic e) {
    (initialDomRect as dynamic)
        .set((dom as dynamic).getBoundingClientRect(), null, null);
  }) as IDisposable);
  return initialDomRect;
}
