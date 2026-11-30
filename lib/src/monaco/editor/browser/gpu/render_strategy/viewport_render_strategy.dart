// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/gpu/renderStrategy/
// viewportRenderStrategy.ts @bfbf12b (488 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * GPU handles (`GPUDevice` / `GPUBuffer` / `GPURenderPassEncoder`) are
//     dynamic handles; `GPULifecycle.createBuffer(...).object` is read the same
//     way. `Float32Array` / `ArrayBuffer` map to `Float32List` / `ByteBuffer`.
//   * `getActiveWindow().devicePixelRatio` goes through [devicePixelRatioProvider]
//     (defaults to 1.0, the headless value).
//   * `Color.Format.CSS.parse` is `ColorFormatCSS.parse`; the static
//     `ViewGpuContext.decorationCssRuleExtractor` / `decorationStyleCache` /
//     `atlas` members are read through the port's statics.
//   * `IViewLineTokens` / `ViewLineRenderingData` are dynamic handles (the
//     real ports exist; reading keeps the source's call shape).
// ---------------------------------------------------------------------------

import 'dart:typed_data' show ByteBuffer, ByteData, Float32List;

import '../../../../base/common/color.dart' show Color, ColorFormatCSS;
import '../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../common/core/cursor_columns.dart' show CursorColumns;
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
import '../../../../base/common/lifecycle.dart' show IReference;
import '../gpu_disposable.dart' show GPUDevice, GPULifecycle;

import '../gpu_utils.dart' show quadVertices;
import '../view_gpu_context.dart' show ViewGpuContext;
import '../renderStrategy/base_render_strategy.dart' show BaseRenderStrategy;
import '../renderStrategy/full_file_render_strategy.wgsl.dart'
    show fullFileRenderStrategyWgsl;

/// 1:1: `const enum Constants`.
abstract final class Constants {
  static const int IndicesPerCell = 6;
  static const int CellBindBufferCapacityIncrement = 32;
  // Will be rounded up to nearest increment
  static const int CellBindBufferInitialCapacity = 63;
}

/// 1:1: `const enum CellBufferInfo`.
abstract final class CellBufferInfo {
  static const int FloatsPerEntry = 6;
  static const int BytesPerEntry = FloatsPerEntry * 4;
  static const int Offset_X = 0;
  static const int Offset_Y = 1;
  static const int Offset_Unused1 = 2;
  static const int Offset_Unused2 = 3;
  static const int GlyphIndex = 4;
  static const int TextureIndex = 5;
}

/// 1:1: `getActiveWindow().devicePixelRatio` seam (headless default 1.0).
double Function() devicePixelRatioProvider = () => 1.0;

/// 1:1: `GPUBufferUsage` bits used here.
abstract final class GPUBufferUsageForViewportStrategy {
  static const int COPY_DST = 8;
  static const int UNIFORM = 64;
  static const int STORAGE = 128;
}

/// 1:1: `export class ViewportRenderStrategy extends BaseRenderStrategy`.
class ViewportRenderStrategy extends BaseRenderStrategy {
  /// The hard cap for line columns that can be rendered by the GPU renderer.
  static const int maxSupportedColumns = 2000;

  @override
  final String type = 'viewport';

  @override
  final String wgsl = fullFileRenderStrategyWgsl;


  int _cellBindBufferLineCapacity = Constants.CellBindBufferInitialCapacity;
  dynamic _cellBindBuffer;

  /// The cell value buffers, these hold the cells and their glyphs. It's
  /// double buffered such that the thread doesn't block when one is being
  /// uploaded to the GPU.
  List<ByteBuffer> _cellValueBuffers = <ByteBuffer>[];
  int _activeDoubleBufferIndex = 0;

  int _visibleObjectCount = 0;
  int _lastViewportLineCount = 0;

  late dynamic _scrollOffsetBindBuffer;
  late Float32List _scrollOffsetValueBuffer;
  bool _scrollInitialized = false;

  late final Emitter<void> _onDidChangeBindGroupEntries =
      register(Emitter<void>());

  /// 1:1: `readonly onDidChangeBindGroupEntries`.
  Event<void> get onDidChangeBindGroupEntries =>
      _onDidChangeBindGroupEntries.event;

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

  ViewportRenderStrategy(
    Object context,
    ViewGpuContext viewGpuContext,
    dynamic device,
    Map<String, Object?> glyphRasterizer,
  ) : super(context, viewGpuContext, device, glyphRasterizer) {
    _rebuildCellBuffer(_cellBindBufferLineCapacity);

    const int scrollOffsetBufferSize = 2;
    _scrollOffsetBindBuffer = register(GPULifecycle.createBuffer(
      device as GPUDevice,
      <String, Object?>{
        'label': 'Monaco scroll offset buffer',
        'size': scrollOffsetBufferSize * 4, // Float32Array.BYTES_PER_ELEMENT
        'usage': GPUBufferUsageForViewportStrategy.UNIFORM |
            GPUBufferUsageForViewportStrategy.COPY_DST,
      },
    ) as IReference<dynamic>).object;
    _scrollOffsetValueBuffer = Float32List(scrollOffsetBufferSize);
  }

  void _rebuildCellBuffer(int lineCount) {
    (_cellBindBuffer)?.destroy();

    // Increase in chunks so resizing a window by hand doesn't keep allocating
    // and throwing away
    final int lineCountWithIncrement =
        (lineCount ~/ Constants.CellBindBufferCapacityIncrement + 1) *
            Constants.CellBindBufferCapacityIncrement;

    final int bufferSize = lineCountWithIncrement *
        ViewportRenderStrategy.maxSupportedColumns *
        Constants.IndicesPerCell *
        4; // Float32Array.BYTES_PER_ELEMENT
    _cellBindBuffer = register(GPULifecycle.createBuffer(
      device as GPUDevice,
      <String, Object?>{
        'label': 'Monaco full file cell buffer',
        'size': bufferSize,
        'usage': GPUBufferUsageForViewportStrategy.STORAGE |
            GPUBufferUsageForViewportStrategy.COPY_DST,
      },
    ) as IReference<dynamic>).object;
    _cellValueBuffers = <ByteBuffer>[
      ByteData(bufferSize).buffer,
      ByteData(bufferSize).buffer,
    ];
    _cellBindBufferLineCapacity = lineCountWithIncrement;
    _lastViewportLineCount = 0;

    _onDidChangeBindGroupEntries.fire(null);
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
  bool onConfigurationChanged(Object e) => true;

  @override
  bool onDecorationsChanged(Object e) => true;

  @override
  bool onTokensChanged(Object e) => true;

  @override
  bool onLinesDeleted(Object e) => true;

  @override
  bool onLinesInserted(Object e) => true;

  @override
  bool onLinesChanged(Object e) => true;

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
  bool onThemeChanged(Object e) => true;

  @override
  bool onLineMappingChanged(Object e) => true;

  @override
  bool onZonesChanged(Object e) => true;

  // #endregion

  @override
  void reset() {
    for (final int bufferIndex in <int>[0, 1]) {
      // Zero out buffer and upload to GPU to prevent stale rows from rendering
      final Float32List buffer = Float32List.view(
          _cellValueBuffers[bufferIndex]);
      buffer.fillRange(0, buffer.length, 0);
      (device as dynamic).queue.writeBuffer(
          _cellBindBuffer, 0, buffer, 0, buffer.lengthInBytes);
    }
    _lastViewportLineCount = 0;
  }

  @override
  int update(Object viewportDataArg, Object viewLineOptionsArg) {
    final ViewportData viewportData = viewportDataArg as ViewportData;
    final ViewLineOptions viewLineOptions = viewLineOptionsArg as ViewLineOptions;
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

    // Zero out cell buffer or rebuild if needed
    if (_cellBindBufferLineCapacity <
        viewportData.endLineNumber - viewportData.startLineNumber + 1) {
      _rebuildCellBuffer(
          viewportData.endLineNumber - viewportData.startLineNumber + 1);
    }
    final Float32List cellBuffer = Float32List.view(
        _cellValueBuffers[_activeDoubleBufferIndex]);
    cellBuffer.fillRange(0, cellBuffer.length, 0);

    final int lineIndexCount = ViewportRenderStrategy.maxSupportedColumns *
        Constants.IndicesPerCell;

    for (y = viewportData.startLineNumber;
        y <= viewportData.endLineNumber;
        y++) {
      // Only attempt to render lines that the GPU renderer can handle
      if (!(viewGpuContext as dynamic)
          .canRender(viewLineOptions, viewportData, y)) {
        continue;
      }

      lineData = viewportData.getViewLineRenderingData(y) as ViewLineRenderingData;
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
          if (x > ViewportRenderStrategy.maxSupportedColumns) {
            break;
          }
          segment = contentSegmenter.getSegmentAtIndex(x);
          if (segment == null) {
            continue;
          }
          chars = segment;

          if (!(lineData.isBasicASCII &&
              viewLineOptions.useMonospaceOptimizations)) {
            charWidth = (glyphRasterizer as dynamic)
                .getTextMetrics(chars)
                .width as num;
          }

          decorationStyleSetColor = null;
          decorationStyleSetBold = null;
          decorationStyleSetOpacity = null;
          decorationStyleSetStrikethrough = null;
          decorationStyleSetStrikethroughThickness = null;
          decorationStyleSetStrikethroughColor = null;

          // Apply supported inline decoration styles to the cell metadata
          for (decoration in lineData.inlineDecorations.cast<InlineDecoration>()) {
            // This is Range.strictContainsPosition except it works at the cell
            // level, it's also inlined to avoid overhead.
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
                final String value =
                    ((rule.styleMap as dynamic).get(r)?.toString() ??
                        '');
                switch (r as String) {
                  case 'color':
                    {
                      // TODO: This parsing and error handling should move into
                      //       canRender so fallback to DOM works
                      final Color? parsedColor =
                          ColorFormatCSS.parse(value);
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
            cellIndex = ((y - 1) * ViewportRenderStrategy.maxSupportedColumns +
                    x) *
                Constants.IndicesPerCell;
            cellBuffer.fillRange(
                cellIndex, cellIndex + CellBufferInfo.FloatsPerEntry, 0);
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
              // Delta from top of layout box (includes line height) to top of
              // the inline box (no line height)
              ((viewportData.lineHeight * dpr -
                          (glyph.fontBoundingBoxAscent +
                              glyph.fontBoundingBoxDescent))
                      .toDouble() /
                  2)
                  .floor() +
              // Delta from top of inline box (no line height) to top of glyph
              // origin. If the glyph was drawn with a top baseline for
              // example, this ends up drawing the glyph correctly using the
              // alphabetical baseline.
              glyph.fontBoundingBoxAscent)
          .round();

          cellIndex = ((y - viewportData.startLineNumber) *
                      ViewportRenderStrategy.maxSupportedColumns +
                  x) *
              Constants.IndicesPerCell;
          cellBuffer[cellIndex + CellBufferInfo.Offset_X] =
              absoluteOffsetX.floorToDouble();
          cellBuffer[cellIndex + CellBufferInfo.Offset_Y] =
              absoluteOffsetY.toDouble();
          cellBuffer[cellIndex + CellBufferInfo.GlyphIndex] =
              glyph.glyphIndex.toDouble();
          cellBuffer[cellIndex + CellBufferInfo.TextureIndex] =
              glyph.pageIndex.toDouble();

          // Adjust the x pixel offset for the next character
          absoluteOffsetX += charWidth;
        }

        tokenStartIndex = tokenEndIndex;
      }

      // Clear to end of line
      fillStartIndex = ((y - viewportData.startLineNumber) *
                  ViewportRenderStrategy.maxSupportedColumns +
              tokenEndIndex) *
          Constants.IndicesPerCell;
      fillEndIndex = ((y - viewportData.startLineNumber) *
              ViewportRenderStrategy.maxSupportedColumns) *
          Constants.IndicesPerCell;
      cellBuffer.fillRange(fillStartIndex, fillEndIndex, 0);
    }

    final int visibleObjectCount =
        (viewportData.endLineNumber - viewportData.startLineNumber + 1) *
            lineIndexCount;
    final int viewportLineCount =
        viewportData.endLineNumber - viewportData.startLineNumber + 1;

    // This render strategy always uploads the whole viewport
    (device as dynamic).queue.writeBuffer(
      _cellBindBuffer,
      0,
      cellBuffer.buffer,
      0,
      visibleObjectCount * 4, // Float32Array.BYTES_PER_ELEMENT
    );

    // Clear stale lines in GPU buffer if viewport shrunk
    if (viewportLineCount < _lastViewportLineCount) {
      final int staleLineCount = _lastViewportLineCount - viewportLineCount;
      final int staleStartOffset =
          visibleObjectCount * 4; // Float32Array.BYTES_PER_ELEMENT
      final int staleByteCount =
          staleLineCount * lineIndexCount * 4; // Float32Array.BYTES_PER_ELEMENT
      // Write zeros from the zeroed cellBuffer for the stale region
      (device as dynamic).queue.writeBuffer(
        _cellBindBuffer,
        staleStartOffset,
        cellBuffer.buffer,
        visibleObjectCount * 4, // Float32Array.BYTES_PER_ELEMENT
        staleByteCount,
      );
    }
    _lastViewportLineCount = viewportLineCount;

    _activeDoubleBufferIndex = _activeDoubleBufferIndex == 1 ? 0 : 1;

    _visibleObjectCount = visibleObjectCount;

    return visibleObjectCount;
  }

  @override
  void draw(Object pass, Object viewportData) {
    if (_visibleObjectCount <= 0) {
      throw BugIndicatingError('Attempt to draw 0 objects');
    }
    (pass as dynamic).draw(quadVertices.length ~/ 2, _visibleObjectCount);
  }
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
