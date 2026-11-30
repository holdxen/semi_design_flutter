// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/gpu/renderStrategy/
// fullFileRenderStrategy.ts @bfbf12b (589 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * GPU handles are dynamic; `GPULifecycle.createBuffer(...)` returns the
//     port's `IReference<T>`, so `.object` is read after an `as` cast.
//   * `Float32Array` / `ArrayBuffer` map to `Float32List` / `ByteBuffer`;
//     `cellBuffer.set(cellBuffer.subarray(a), b)` becomes
//     `setRange(b, cellBuffer, a, cellBuffer.length)`.
//   * `getActiveWindow().devicePixelRatio` goes through
//     [devicePixelRatioProvider] (shared with `viewportRenderStrategy`).
//   * Event payloads arrive as `Object` (the base's handler signatures), read
//     through a `dynamic` view exactly like the source property accesses.
//   * `ViewEventType` numeric tags come from the port's `ViewEventType`.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show ByteBuffer, ByteData, Float32List;

import '../../../../base/common/color.dart' show Color, ColorFormatCSS;
import '../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../../base/common/lifecycle.dart' show IReference;
import '../../../common/core/cursor_columns.dart' show CursorColumns;
import '../../../common/view_events.dart' show ViewEventType;
import '../../../common/viewLayout/view_lines_viewport_data.dart'
    show ViewportData;
import '../../../common/view_model.dart' show ViewLineRenderingData;
import '../../../common/viewModel/inline_decorations.dart'
    show InlineDecoration;
import '../../viewParts/viewLines/view_line_options.dart'
    show ViewLineOptions;
import '../atlas/atlas.dart' show ITextureAtlasPageGlyph;
import '../content_segmenter.dart'
    show IContentSegmenter, createContentSegmenter;
import '../gpu.dart' show BindingId;
import '../gpu_disposable.dart' show GPULifecycle;
import '../gpu_utils.dart' show quadVertices;
import '../view_gpu_context.dart' show ViewGpuContext;
import '../renderStrategy/base_render_strategy.dart' show BaseRenderStrategy;
import '../renderStrategy/full_file_render_strategy.wgsl.dart'
    show fullFileRenderStrategyWgsl;

/// 1:1: `const enum Constants`.
abstract final class FullFileConstants {
  static const int IndicesPerCell = 6;
}

/// 1:1: `const enum CellBufferInfo`.
abstract final class FullFileCellBufferInfo {
  static const int FloatsPerEntry = 6;
  static const int BytesPerEntry = FloatsPerEntry * 4;
  static const int Offset_X = 0;
  static const int Offset_Y = 1;
  static const int Offset_Unused1 = 2;
  static const int Offset_Unused2 = 3;
  static const int GlyphIndex = 4;
  static const int TextureIndex = 5;
}

/// 1:1: `GPUBufferUsage` bits used here.
abstract final class GPUBufferUsageForFullFileStrategy {
  static const int COPY_DST = 8;
  static const int UNIFORM = 64;
  static const int STORAGE = 128;
}

/// 1:1: `getActiveWindow().devicePixelRatio` seam (headless default 1.0).
/// Shared with `viewportRenderStrategy` (same source expression).
double Function() devicePixelRatioProvider = () => 1.0;

/// 1:1: `type QueuedBufferEvent = ViewConfigurationChangedEvent |
/// ViewLineMappingChangedEvent | ViewLinesDeletedEvent | ViewZonesChangedEvent`.
/// Carried structurally; `type` + the event-specific fields are read
/// dynamically, exactly like the source's discriminated union.
typedef QueuedBufferEvent = Object;

/// 1:1: `export class FullFileRenderStrategy extends BaseRenderStrategy`.
///
/// A render strategy that tracks a large buffer, uploading only dirty lines as
/// they change and leveraging heavy caching. This is the most performant
/// strategy but has limitations around long lines and too many lines.
class FullFileRenderStrategy extends BaseRenderStrategy {
  /// The hard cap for line count that can be rendered by the GPU renderer.
  static const int maxSupportedLines = 3000;

  /// The hard cap for line columns that can be rendered by the GPU renderer.
  static const int maxSupportedColumns = 200;

  @override
  final String type = 'fullfile';

  @override
  final String wgsl = fullFileRenderStrategyWgsl;

  dynamic _cellBindBuffer;

  /// The cell value buffers, these hold the cells and their glyphs. It's
  /// double buffered such that the thread doesn't block when one is being
  /// uploaded to the GPU.
  late List<ByteBuffer> _cellValueBuffers;
  int _activeDoubleBufferIndex = 0;

  final List<Set<int>> _upToDateLines = <Set<int>>[
    <int>{},
    <int>{},
  ];
  int _visibleObjectCount = 0;
  int _finalRenderedLine = 0;

  late dynamic _scrollOffsetBindBuffer;
  late Float32List _scrollOffsetValueBuffer;
  bool _scrollInitialized = false;

  final List<List<QueuedBufferEvent>> _queuedBufferUpdates =
      <List<QueuedBufferEvent>>[<QueuedBufferEvent>[], <QueuedBufferEvent>[]];

  @override
  List<Object> get bindGroupEntries => <Object>[
        <String, Object?>{
          'binding': BindingId.Cells,
          'resource': <String, Object?>{'buffer': _cellBindBuffer},
        },
        <String, Object?>{
          'binding': BindingId.ScrollOffset,
          'resource': <String, Object?>{'buffer': _scrollOffsetBindBuffer},
        },
      ];

  /// Truth-replay constructor: skips GPU buffer allocation and seeds the
  /// invalidation state directly. Not part of the TS source.
  FullFileRenderStrategy.forReplay()
      : super(_ReplayViewController(), Object(), Object(), <String, Object?>{});

  FullFileRenderStrategy(
    Object context,
    ViewGpuContext viewGpuContext,
    dynamic device,
    Map<String, Object?> glyphRasterizer,
  ) : super(context, viewGpuContext, device, glyphRasterizer) {
    final int bufferSize = FullFileRenderStrategy.maxSupportedLines *
        FullFileRenderStrategy.maxSupportedColumns *
        FullFileConstants.IndicesPerCell *
        4; // Float32Array.BYTES_PER_ELEMENT
    _cellBindBuffer = register(GPULifecycle.createBuffer(
      device,
      <String, Object?>{
        'label': 'Monaco full file cell buffer',
        'size': bufferSize,
        'usage': GPUBufferUsageForFullFileStrategy.STORAGE |
            GPUBufferUsageForFullFileStrategy.COPY_DST,
      },
    ) as IReference<dynamic>)
        .object;
    _cellValueBuffers = <ByteBuffer>[
      ByteData(bufferSize).buffer,
      ByteData(bufferSize).buffer,
    ];

    const int scrollOffsetBufferSize = 2;
    _scrollOffsetBindBuffer = register(GPULifecycle.createBuffer(
      device,
      <String, Object?>{
        'label': 'Monaco scroll offset buffer',
        'size': scrollOffsetBufferSize * 4, // Float32Array.BYTES_PER_ELEMENT
        'usage': GPUBufferUsageForFullFileStrategy.UNIFORM |
            GPUBufferUsageForFullFileStrategy.COPY_DST,
      },
    ) as IReference<dynamic>)
        .object;
    _scrollOffsetValueBuffer = Float32List(scrollOffsetBufferSize);
  }

  // #region Event handlers

  // The primary job of these handlers is to:
  // 1. Invalidate the up to date line cache, which will cause the line to be
  //    re-rendered when it's _within the viewport_.
  // 2. Pass relevant events on to the render function so it can force certain
  //    line ranges to be re-rendered even if they're not in the viewport. For
  //    example when a view zone is added, there are lines that used to be
  //    visible but are no longer, so those ranges must be cleared and uploaded
  //    to the GPU.

  @override
  bool onConfigurationChanged(Object e) {
    _invalidateAllLines();
    _queueBufferUpdate(e);
    return true;
  }

  @override
  bool onDecorationsChanged(Object e) {
    _invalidateAllLines();
    return true;
  }

  @override
  bool onTokensChanged(Object e) {
    // TODO: This currently fires for the entire viewport whenever scrolling
    //       stops https://github.com/microsoft/vscode/issues/233942
    for (final dynamic range
        in (e as dynamic).ranges as Iterable<dynamic>) {
      _invalidateLineRange(
          range.fromLineNumber as int, range.toLineNumber as int);
    }
    return true;
  }

  @override
  bool onLinesDeleted(Object e) {
    // TODO: This currently invalidates everything after the deleted line, it
    //       could shift the line data up to retain some up to date lines
    // TODO: This does not invalidate lines that are no longer in the file
    _invalidateLinesFrom((e as dynamic).fromLineNumber as int);
    _queueBufferUpdate(e);
    return true;
  }

  @override
  bool onLinesInserted(Object e) {
    // TODO: This currently invalidates everything after the deleted line, it
    //       could shift the line data up to retain some up to date lines
    _invalidateLinesFrom((e as dynamic).fromLineNumber as int);
    return true;
  }

  @override
  bool onLinesChanged(Object e) {
    final dynamic event = e;
    _invalidateLineRange(event.fromLineNumber as int,
        (event.fromLineNumber as int) + (event.count as int));
    return true;
  }

  @override
  bool onScrollChanged(Object? e) {
    if (storeIsDisposed) {
      return false;
    }
    final double dpr = devicePixelRatioProvider();
    final dynamic event = e;
    _scrollOffsetValueBuffer[0] = ((event?.scrollLeft ??
            ((context as dynamic).viewLayout.getCurrentScrollLeft() as num))
        .toDouble()) *
        dpr;
    _scrollOffsetValueBuffer[1] = ((event?.scrollTop ??
            ((context as dynamic).viewLayout.getCurrentScrollTop() as num))
        .toDouble()) *
        dpr;
    (device as dynamic).queue.writeBuffer(
        _scrollOffsetBindBuffer, 0, _scrollOffsetValueBuffer);
    return true;
  }

  @override
  bool onThemeChanged(Object e) {
    _invalidateAllLines();
    return true;
  }

  @override
  bool onLineMappingChanged(Object e) {
    _invalidateAllLines();
    _queueBufferUpdate(e);
    return true;
  }

  @override
  bool onZonesChanged(Object e) {
    _invalidateAllLines();
    _queueBufferUpdate(e);

    return true;
  }

  // #endregion

  // --- truth-replay seams (not part of the TS source) ----------------------

  /// Seeds `_upToDateLines` (both buffers).
  void installUpToDateLines(Set<int> zero, Set<int> one) {
    _upToDateLines[0] = zero;
    _upToDateLines[1] = one;
  }

  /// Reads `_upToDateLines` (both buffers), sorted.
  ({List<int> zero, List<int> one}) readUpToDateLines() => (
        zero: _upToDateLines[0].toList()..sort(),
        one: _upToDateLines[1].toList()..sort(),
      );

  /// Reads `_queuedBufferUpdates` lengths.
  ({int zero, int one}) readQueuedBufferUpdateCounts() => (
        zero: _queuedBufferUpdates[0].length,
        one: _queuedBufferUpdates[1].length,
      );

  /// 1:1: `_invalidateAllLines()` (public for replay parity).
  void invalidateAllLines() => _invalidateAllLines();

  /// 1:1: `_invalidateLinesFrom(lineNumber)` (public for replay parity).
  void invalidateLinesFrom(int lineNumber) => _invalidateLinesFrom(lineNumber);

  /// 1:1: `_invalidateLineRange(from, to)` (public for replay parity).
  void invalidateLineRange(int fromLineNumber, int toLineNumber) =>
      _invalidateLineRange(fromLineNumber, toLineNumber);

  /// 1:1: `_queueBufferUpdate(e)` (public for replay parity).
  void queueBufferUpdateForReplay(QueuedBufferEvent e) => _queueBufferUpdate(e);

  void _invalidateAllLines() {
    _upToDateLines[0].clear();
    _upToDateLines[1].clear();
  }

  void _invalidateLinesFrom(int lineNumber) {
    for (final int i in <int>[0, 1]) {
      final Set<int> upToDateLines = _upToDateLines[i];
      for (final int upToDateLine in upToDateLines.toList()) {
        if (upToDateLine >= lineNumber) {
          upToDateLines.remove(upToDateLine);
        }
      }
    }
  }

  void _invalidateLineRange(int fromLineNumber, int toLineNumber) {
    for (int i = fromLineNumber; i <= toLineNumber; i++) {
      _upToDateLines[0].remove(i);
      _upToDateLines[1].remove(i);
    }
  }

  @override
  void reset() {
    _invalidateAllLines();
    for (final int bufferIndex in <int>[0, 1]) {
      // Zero out buffer and upload to GPU to prevent stale rows from rendering
      final Float32List buffer =
          Float32List.view(_cellValueBuffers[bufferIndex]);
      buffer.fillRange(0, buffer.length, 0);
      (device as dynamic).queue.writeBuffer(_cellBindBuffer, 0, buffer.buffer,
          0, buffer.lengthInBytes);
    }
    _finalRenderedLine = 0;
  }

  @override
  int update(Object viewportDataArg, Object viewLineOptionsArg) {
    final ViewportData viewportData = viewportDataArg as ViewportData;
    final ViewLineOptions viewLineOptions =
        viewLineOptionsArg as ViewLineOptions;
    // IMPORTANT: This is a hot function. Variables are pre-allocated and
    // shared within the loop. This is done so we don't need to trust the JIT
    // compiler to do this optimization to avoid potential additional blocking
    // time in garbage collector which is a common cause of dropped frames.

    String chars = '';
    String? segment;
    num charWidth = 0;
    int y = 0;
    int x = 0;
    num absoluteOffsetX = 0;
    int absoluteOffsetY = 0;
    int tabXOffset = 0;
    late ITextureAtlasPageGlyph glyph;
    int cellIndex = 0;

    int tokenStartIndex = 0;
    int tokenEndIndex = 0;
    int tokenMetadata = 0;

    bool? decorationStyleSetBold;
    int? decorationStyleSetColor;
    double? decorationStyleSetOpacity;
    bool? decorationStyleSetStrikethrough;
    double? decorationStyleSetStrikethroughThickness;
    int? decorationStyleSetStrikethroughColor;

    late ViewLineRenderingData lineData;
    late InlineDecoration decoration;
    int fillStartIndex = 0;
    int fillEndIndex = 0;

    late dynamic tokens;

    final double dpr = devicePixelRatioProvider();
    late IContentSegmenter contentSegmenter;

    if (!_scrollInitialized) {
      onScrollChanged(null);
      _scrollInitialized = true;
    }

    // Update cell data
    final Float32List cellBuffer = Float32List.view(
        _cellValueBuffers[_activeDoubleBufferIndex]);
    final int lineIndexCount = FullFileRenderStrategy.maxSupportedColumns *
        FullFileConstants.IndicesPerCell;

    final Set<int> upToDateLines = _upToDateLines[_activeDoubleBufferIndex];
    int dirtyLineStart = 3000;
    int dirtyLineEnd = 0;

    // Handle any queued buffer updates
    final List<QueuedBufferEvent> queuedBufferUpdates =
        _queuedBufferUpdates[_activeDoubleBufferIndex];
    while (queuedBufferUpdates.isNotEmpty) {
      final QueuedBufferEvent e = queuedBufferUpdates.removeAt(0);
      final dynamic event = e;
      switch (event.type as int) {
        // TODO: Refine these cases so we're not throwing away everything
        case ViewEventType.ViewConfigurationChanged:
        case ViewEventType.ViewLineMappingChanged:
        case ViewEventType.ViewZonesChanged:
          {
            cellBuffer.fillRange(0, cellBuffer.length, 0);

            dirtyLineStart = 1;
            dirtyLineEnd = mathMax(dirtyLineEnd, _finalRenderedLine);
            _finalRenderedLine = 0;
            break;
          }
        case ViewEventType.ViewLinesDeleted:
          {
            // Shift content below deleted line up
            final int deletedLineContentStartIndex =
                ((event.fromLineNumber as int) - 1) *
                    FullFileRenderStrategy.maxSupportedColumns *
                    FullFileConstants.IndicesPerCell;
            final int deletedLineContentEndIndex =
                (event.toLineNumber as int) *
                    FullFileRenderStrategy.maxSupportedColumns *
                    FullFileConstants.IndicesPerCell;
            final int nullContentStartIndex =
                (_finalRenderedLine -
                        ((event.toLineNumber as int) -
                            (event.fromLineNumber as int) +
                            1)) *
                    FullFileRenderStrategy.maxSupportedColumns *
                    FullFileConstants.IndicesPerCell;
            // TS: `cellBuffer.set(cellBuffer.subarray(from), to)`
            cellBuffer.setRange(deletedLineContentStartIndex,
                cellBuffer.length, cellBuffer, deletedLineContentEndIndex);

            // Zero out content on lines that are no longer valid
            cellBuffer.fillRange(
                nullContentStartIndex < 0 ? 0 : nullContentStartIndex,
                cellBuffer.length,
                0);

            // Update dirty lines and final rendered line
            dirtyLineStart = mathMin(
                dirtyLineStart, event.fromLineNumber as int);
            dirtyLineEnd = mathMax(dirtyLineEnd, _finalRenderedLine);
            _finalRenderedLine -= (event.toLineNumber as int) -
                (event.fromLineNumber as int) +
                1;
            break;
          }
      }
    }

    for (y = viewportData.startLineNumber;
        y <= viewportData.endLineNumber;
        y++) {
      // Only attempt to render lines that the GPU renderer can handle
      if (!(viewGpuContext as dynamic)
          .canRender(viewLineOptions, viewportData, y)) {
        fillStartIndex = ((y - 1) *
                FullFileRenderStrategy.maxSupportedColumns) *
            FullFileConstants.IndicesPerCell;
        fillEndIndex = (y * FullFileRenderStrategy.maxSupportedColumns) *
            FullFileConstants.IndicesPerCell;
        cellBuffer.fillRange(fillStartIndex, fillEndIndex, 0);

        dirtyLineStart = mathMin(dirtyLineStart, y);
        dirtyLineEnd = mathMax(dirtyLineEnd, y);

        continue;
      }

      // Skip updating the line if it's already up to date
      if (upToDateLines.contains(y)) {
        continue;
      }

      dirtyLineStart = mathMin(dirtyLineStart, y);
      dirtyLineEnd = mathMax(dirtyLineEnd, y);

      lineData =
          viewportData.getViewLineRenderingData(y) as ViewLineRenderingData;
      tabXOffset = 0;

      contentSegmenter = createContentSegmenter(lineData, viewLineOptions);
      charWidth = viewLineOptions.spaceWidth * dpr;
      absoluteOffsetX = (lineData.minColumn - 1) * charWidth;

      tokens = lineData.tokens;
      tokenStartIndex = lineData.minColumn - 1;
      tokenEndIndex = 0;
      for (int tokenIndex = 0,
              tokensLen = tokens.getCount() as int;
          tokenIndex < tokensLen;
          tokenIndex++) {
        tokenEndIndex = tokens.getEndOffset(tokenIndex) as int;
        if (tokenEndIndex <= tokenStartIndex) {
          // The faux indent part of the line should have no token type
          continue;
        }

        tokenMetadata = tokens.getMetadata(tokenIndex) as int;

        for (x = tokenStartIndex; x < tokenEndIndex; x++) {
          // Only render lines that do not exceed maximum columns
          if (x > FullFileRenderStrategy.maxSupportedColumns) {
            break;
          }
          segment = contentSegmenter.getSegmentAtIndex(x);
          if (segment == null) {
            continue;
          }
          chars = segment;

          if (!(lineData.isBasicASCII &&
              viewLineOptions.useMonospaceOptimizations)) {
            charWidth = ((glyphRasterizer as dynamic).getTextMetrics(chars)
                    .width) as num;
          }

          decorationStyleSetColor = null;
          decorationStyleSetBold = null;
          decorationStyleSetOpacity = null;
          decorationStyleSetStrikethrough = null;
          decorationStyleSetStrikethroughThickness = null;
          decorationStyleSetStrikethroughColor = null;

          // Apply supported inline decoration styles to the cell metadata
          for (decoration in lineData.inlineDecorations
              .cast<InlineDecoration>()) {
            // This is Range.strictContainsPosition except it works at the
            // cell level, it's also inlined to avoid overhead.
            if ((y < decoration.range.startLineNumber ||
                    y > decoration.range.endLineNumber) ||
                (y == decoration.range.startLineNumber &&
                    x < decoration.range.startColumn - 1) ||
                (y == decoration.range.endLineNumber &&
                    x >= decoration.range.endColumn - 1)) {
              continue;
            }

            final List<dynamic> rules =
                (ViewGpuContext.decorationCssRuleExtractor as dynamic)
                    .getStyleRules(
                        ((viewGpuContext as dynamic).canvas as dynamic)
                            .domNode,
                        decoration.inlineClassName) as List<dynamic>;
            for (final dynamic rule in rules) {
              for (final dynamic r in rule.style as Iterable<dynamic>) {
                final String value = ((rule.styleMap as dynamic)
                        .get(r)
                        ?.toString() ??
                    '');
                switch (r as String) {
                  case 'color':
                    {
                      // TODO: This parsing and error handling should move
                      //       into canRender so fallback to DOM works
                      final Color? parsedColor = ColorFormatCSS.parse(value);
                      if (parsedColor == null) {
                        throw BugIndicatingError(
                            'Invalid color format $value');
                      }
                      decorationStyleSetColor =
                          parsedColor.toNumber32Bit();
                      break;
                    }
                  case 'font-weight':
                    {
                      final int parsedValue = parseCssFontWeight(value);
                      if (parsedValue >= 400) {
                        decorationStyleSetBold = true;
                        // TODO: Set bold
                        // (https://github.com/microsoft/vscode/issues/237584)
                      } else {
                        decorationStyleSetBold = false;
                        // TODO: Set normal
                        // (https://github.com/microsoft/vscode/issues/237584)
                      }
                      break;
                    }
                  case 'opacity':
                    {
                      final double parsedValue = parseCssOpacity(value);
                      decorationStyleSetOpacity = parsedValue;
                      break;
                    }
                  case 'text-decoration':
                  case 'text-decoration-line':
                    {
                      if (value == 'line-through') {
                        decorationStyleSetStrikethrough = true;
                      }
                      break;
                    }
                  case 'text-decoration-thickness':
                    {
                      final RegExpMatch? match =
                          RegExp(r'^(\d+(?:\.\d+)?)px$').firstMatch(value);
                      if (match != null) {
                        decorationStyleSetStrikethroughThickness =
                            double.parse(match.group(1)!);
                      }
                      break;
                    }
                  case 'text-decoration-color':
                    {
                      String colorValue = value;
                      final RegExpMatch? varMatch = RegExp(
                              r'^var\((--[^,]+),\s*(?:initial|inherit)\)$')
                          .firstMatch(value);
                      if (varMatch != null) {
                        colorValue =
                            (ViewGpuContext.decorationCssRuleExtractor
                                    as dynamic)
                                .resolveCssVariable(
                                    ((viewGpuContext as dynamic).canvas
                                            as dynamic)
                                        .domNode,
                                    varMatch.group(1)!) as String;
                      }
                      final Color? parsedColor =
                          ColorFormatCSS.parse(colorValue);
                      if (parsedColor != null) {
                        decorationStyleSetStrikethroughColor =
                            parsedColor.toNumber32Bit();
                      }
                      break;
                    }
                  case 'text-decoration-style':
                    {
                      // These are validated in canRender and use default
                      // behavior
                      break;
                    }
                  default:
                    throw BugIndicatingError(
                        'Unexpected inline decoration style');
                }
              }
            }
          }

          if (chars == ' ' || chars == '\t') {
            // Zero out glyph to ensure it doesn't get rendered
            cellIndex = ((y - 1) *
                        FullFileRenderStrategy.maxSupportedColumns +
                    x) *
                FullFileConstants.IndicesPerCell;
            cellBuffer.fillRange(cellIndex,
                cellIndex + FullFileCellBufferInfo.FloatsPerEntry, 0);
            // Adjust xOffset for tab stops
            if (chars == '\t') {
              // Find the pixel offset between the current position and the
              // next tab stop
              final int offsetBefore = x + tabXOffset;
              tabXOffset = CursorColumns.nextRenderTabStop(
                  x + tabXOffset, lineData.tabSize);
              absoluteOffsetX += charWidth * (tabXOffset - offsetBefore);
              // Convert back to offset excluding x and the current character
              tabXOffset -= x + 1;
            } else {
              absoluteOffsetX += charWidth;
            }
            continue;
          }

          final int decorationStyleSetId =
              (ViewGpuContext.decorationStyleCache as dynamic).getOrCreateEntry(
            decorationStyleSetColor,
            decorationStyleSetBold,
            decorationStyleSetOpacity,
            decorationStyleSetStrikethrough,
            decorationStyleSetStrikethroughThickness,
            decorationStyleSetStrikethroughColor,
          ) as int;
          glyph = ((viewGpuContext as dynamic).atlasInstance as dynamic)
              .getGlyph(glyphRasterizer, chars, tokenMetadata,
                  decorationStyleSetId, absoluteOffsetX) as ITextureAtlasPageGlyph;

          absoluteOffsetY = (viewportData.relativeVerticalOffset[
                          y - viewportData.startLineNumber]
                      .toDouble() *
                  dpr +
              ((viewportData.lineHeight * dpr -
                          (glyph.fontBoundingBoxAscent +
                              glyph.fontBoundingBoxDescent))
                      .toDouble() /
                  2)
                  .floor() +
              glyph.fontBoundingBoxAscent)
          .round();

          cellIndex = ((y - 1) * FullFileRenderStrategy.maxSupportedColumns +
                  x) *
              FullFileConstants.IndicesPerCell;
          cellBuffer[cellIndex + FullFileCellBufferInfo.Offset_X] =
              absoluteOffsetX.floorToDouble();
          cellBuffer[cellIndex + FullFileCellBufferInfo.Offset_Y] =
              absoluteOffsetY.toDouble();
          cellBuffer[cellIndex + FullFileCellBufferInfo.GlyphIndex] =
              glyph.glyphIndex.toDouble();
          cellBuffer[cellIndex + FullFileCellBufferInfo.TextureIndex] =
              glyph.pageIndex.toDouble();

          // Adjust the x pixel offset for the next character
          absoluteOffsetX += charWidth;
        }

        tokenStartIndex = tokenEndIndex;
      }

      // Clear to end of line
      fillStartIndex = ((y - 1) * FullFileRenderStrategy.maxSupportedColumns +
              tokenEndIndex) *
          FullFileConstants.IndicesPerCell;
      fillEndIndex = (y * FullFileRenderStrategy.maxSupportedColumns) *
          FullFileConstants.IndicesPerCell;
      cellBuffer.fillRange(fillStartIndex, fillEndIndex, 0);

      upToDateLines.add(y);
    }

    final int visibleObjectCount =
        (viewportData.endLineNumber - viewportData.startLineNumber + 1) *
            lineIndexCount;

    // Only write when there is changed data
    dirtyLineStart = mathMin(dirtyLineStart, FullFileRenderStrategy.maxSupportedLines);
    dirtyLineEnd = mathMin(dirtyLineEnd, FullFileRenderStrategy.maxSupportedLines);
    if (dirtyLineStart <= dirtyLineEnd) {
      // Write buffer and swap it out to unblock writes
      (device as dynamic).queue.writeBuffer(
        _cellBindBuffer,
        (dirtyLineStart - 1) * lineIndexCount * 4,
        cellBuffer.buffer,
        (dirtyLineStart - 1) * lineIndexCount * 4,
        (dirtyLineEnd - dirtyLineStart + 1) * lineIndexCount * 4,
      );
    }

    _finalRenderedLine = mathMax(_finalRenderedLine, dirtyLineEnd);

    _activeDoubleBufferIndex = _activeDoubleBufferIndex == 1 ? 0 : 1;

    _visibleObjectCount = visibleObjectCount;

    return visibleObjectCount;
  }

  @override
  void draw(Object pass, Object viewportDataArg) {
    final ViewportData viewportData = viewportDataArg as ViewportData;
    if (_visibleObjectCount <= 0) {
      throw BugIndicatingError('Attempt to draw 0 objects');
    }
    (pass as dynamic).draw(
      quadVertices.length ~/ 2,
      _visibleObjectCount,
      null,
      (viewportData.startLineNumber - 1) *
          FullFileRenderStrategy.maxSupportedColumns,
    );
  }

  /// Queue updates that need to happen on the active buffer, not just the
  /// cache. This will be deferred to when the actual cell buffer is changed
  /// since the active buffer could be locked by the GPU which would block the
  /// main thread.
  void _queueBufferUpdate(QueuedBufferEvent e) {
    _queuedBufferUpdates[0].add(e);
    _queuedBufferUpdates[1].add(e);
  }
}

/// Minimal `ViewContext` stand-in for the truth-replay constructor: the base
/// class only calls `addEventHandler`.
class _ReplayViewController {
  void addEventHandler(Object handler) {}
  void removeEventHandler(Object handler) {}
}

/// 1:1: `parseCssFontWeight(value)`.
int parseCssFontWeight(String value) {
  switch (value) {
    case 'lighter':
    case 'normal':
      return 400;
    case 'bolder':
    case 'bold':
      return 700;
  }
  return int.parse(value);
}

/// 1:1: `parseCssOpacity(value)`.
double parseCssOpacity(String value) {
  if (value.endsWith('%')) {
    return double.parse(value.substring(0, value.length - 1)) / 100;
  }
  if (RegExp(r'^\d+(?:\.\d*)').hasMatch(value)) {
    return double.parse(value);
  }
  return 1;
}

int mathMin(int a, int b) => a < b ? a : b;
int mathMax(int a, int b) => a > b ? a : b;
