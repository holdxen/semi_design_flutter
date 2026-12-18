// Inlay-hint rendering as real injected text on the model.
//
// Upstream reference (`bfbf12b35b9`): the decoration half of
// `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
// (`_updateHintsDecorators`, `_getLayoutInfo`, `fixSpace`,
// `_MAX_DECORATORS`, `InlayHintDecorationRenderInfo`, `_fillInColors`).
//
// This is the port's answer to "can inlay hints be folded/wrapped as injected
// text instead of an overlay?" — yes: a hint is one `before`/`after` decoration
// on its anchor range whose `ModelDecorationInjectedTextOptions` carries the
// label, the cursor stops and the whitespace width. The model then exposes the
// runs through `Document.getInjectedTextInInterval` /
// `TextModel.getLineInjectedText`, `LineInjectedText.applyInjectedText` builds
// the rendered line, and [InjectedTextProjection] answers the column mapping
// and caret-movement questions.
//
// Mapped from upstream:
//  * `paddingLeft` / `paddingRight` become width-only injections
//    (`content: ''` plus `widthInEm = ((fontSize / 3) | 0) / editorFontSize`),
//    with the trailing one asking for a right cursor stop;
//  * each label part is its own injection, `attachedData` is a
//    [RenderedInlayHintLabelPart] so hover / the link gesture can find the part
//    (upstream `RenderedInlayHintLabelPart(item, index)`);
//  * a label space/tab becomes a no-break space ([fixInlayHintSpace]) so the
//    hint never wraps inside itself;
//  * the last part without `paddingRight` gets
//    [InjectedTextCursorStops.right], everything else [InjectedTextCursorStops.none]
//    (upstream `isLast && !item.hint.paddingRight ? Right : None`);
//  * a line's labels are trimmed to `maximumLength` with a trailing `…`
//    (`currentLineInfo.totalLen` bookkeeping), and the decoration list stops
//    after [maxDecorations] injections;
//  * `_getLayoutInfo` resolves the effective font size / family and
//    `isUniform` exactly as upstream does.
//
// Not ported here (they need editor state, reported as hooks): the
// `_cursorInfo` fixed-length pass (it keeps the caret from jumping while
// typing), the `DynamicCssRules` class-name refs (Dart has no CSS; the kind is
// reported through [inlayHintForegroundColorId] /
// [inlayHintBackgroundColorId] instead), and the accessibility
// `getInlayHintsForLine` view.
import '../language/inlay_hint.dart';
import '../textbuffer/decorations.dart'
    show DecorationSpec, ModelDecoration, ModelDecorationInjectedTextOptions;
import '../textbuffer/document.dart';
import '../textbuffer/interval_tree.dart'
    show DecorationOptionsLike, TrackedRangeStickiness;
import '../textbuffer/line_injected_text.dart';

/// Sentinel attached to a padding whitespace injection.
///
/// 1:1: `InlayHintsController._whitespaceData` — the fixed-length pass checks
/// `opts.attachedData !== InlayHintsController._whitespaceData` to skip
/// whitespace runs.
class InlayHintWhitespaceData {
  const InlayHintWhitespaceData();

  @override
  String toString() => 'InlayHintWhitespaceData';
}

/// The shared padding-whitespace payload.
const InlayHintWhitespaceData inlayHintWhitespaceData =
    InlayHintWhitespaceData();

/// 1:1: `InlayHintsController._getLayoutInfo()`.
class InlayHintLayoutInfo {
  const InlayHintLayoutInfo({
    required this.fontSize,
    required this.fontFamily,
    required this.padding,
    required this.isUniform,
    required this.editorFontSize,
    required this.editorFontFamily,
  });

  /// Resolves the option values like upstream `_getLayoutInfo`:
  /// `fontSize` falls back to the editor font size when it is unset (`0`), or
  /// below `5`, or above the editor font size; `fontFamily` falls back when it
  /// is empty; `isUniform` is true only when no padding is requested and the
  /// resolved font matches the editor font.
  factory InlayHintLayoutInfo.resolve({
    int fontSize = 0,
    String fontFamily = '',
    bool padding = false,
    required int editorFontSize,
    required String editorFontFamily,
  }) {
    int resolvedFontSize = fontSize;
    if (resolvedFontSize == 0 ||
        resolvedFontSize < 5 ||
        resolvedFontSize > editorFontSize) {
      resolvedFontSize = editorFontSize;
    }
    final String resolvedFontFamily =
        fontFamily.isEmpty ? editorFontFamily : fontFamily;
    final bool isUniform = !padding &&
        resolvedFontFamily == editorFontFamily &&
        resolvedFontSize == editorFontSize;
    return InlayHintLayoutInfo(
      fontSize: resolvedFontSize,
      fontFamily: resolvedFontFamily,
      padding: padding,
      isUniform: isUniform,
      editorFontSize: editorFontSize,
      editorFontFamily: editorFontFamily,
    );
  }

  final int fontSize;
  final String fontFamily;
  final bool padding;
  final bool isUniform;

  /// `editor.fontSize` — the denominator of the injected `widthInEm`.
  final int editorFontSize;

  /// `editor.fontFamily`.
  final String editorFontFamily;

  /// 1:1: `const widthInPixels = (fontSize / 3) | 0; widthInEm = widthInPixels /
  /// editorFontSize;` — the em width of one padding half.
  double get whitespaceWidthInEm {
    final int widthInPixels = (fontSize / 3).floor();
    return editorFontSize <= 0 ? 0 : widthInPixels / editorFontSize;
  }

  @override
  String toString() => 'InlayHintLayoutInfo($fontSize, $fontFamily, '
      'padding: $padding, uniform: $isUniform)';
}

/// One planned injected-text decoration (upstream
/// `InlayHintDecorationRenderInfo` without the class-name ref).
class InlayHintDecorationSpec {
  const InlayHintDecorationSpec({
    required this.item,
    required this.decoration,
    required this.direction,
    required this.content,
    required this.cursorStops,
    this.attachedData,
    this.widthInEm,
  });

  final InlayHintItem item;
  final DecorationSpec decoration;
  final InlayHintAnchorDirection direction;

  /// The injected content (already passed through [fixInlayHintSpace]).
  final String content;

  /// [InjectedTextCursorStops] value carried on the options.
  final int cursorStops;

  /// [RenderedInlayHintLabelPart] for a label part, [inlayHintWhitespaceData]
  /// for padding.
  final Object? attachedData;

  /// Non-null for width-only (whitespace) injections.
  final double? widthInEm;

  @override
  String toString() =>
      'InlayHintDecorationSpec($direction, "$content", stops $cursorStops)';
}

/// A decoded injected run found by [InlayHintsInjectionLayer.hitTest].
class InlayHintInjectedTextHit {
  const InlayHintInjectedTextHit({
    required this.injectedText,
    required this.item,
    this.part,
    this.isWhitespace = false,
  });

  final LineInjectedText injectedText;
  final InlayHintItem item;

  /// The label part when the run carries one; null for padding.
  final RenderedInlayHintLabelPart? part;

  final bool isWhitespace;
}

/// 1:1: `fixSpace(str)` — `str.replace(/[ \t]/g, '\xa0')`.
String fixInlayHintSpace(String text) =>
    text.replaceAll(RegExp('[ \t]'), '\u00a0');

/// The character cells one injected run occupies on the ported character grid.
///
/// Upstream lays fixed-width injected text out by measuring its em width
/// (`_getLayoutInfo`'s `widthInEm` is consumed by
/// `LineInjectedText.getFixedWidthInjectedTextRanges` and the line renderer
/// paints the run in a box of that width). The port's rows lay text out on a
/// character grid, so a width-only run (the `paddingLeft` / `paddingRight`
/// whitespace) is materialised as `ceil(widthInEm * fontSize / charWidth)`
/// space cells. The row renderer and the column mapping must agree on that
/// number, which is why the rule lives next to the layer that creates the runs.
int injectedTextCellsForRun(
  LineInjectedText run, {
  required double fontSize,
  required double charWidth,
}) {
  final double? widthInEm = run.options.widthInEm;
  if (widthInEm == null || widthInEm <= 0 || fontSize <= 0 || charWidth <= 0) {
    return 0;
  }
  return (widthInEm * fontSize / charWidth).ceil();
}

/// 1:1: `_fillInColors` — the theme colour ids per [InlayHintKind].
String inlayHintForegroundColorId(InlayHintKind kind) => switch (kind) {
      InlayHintKind.parameter => 'editorInlayHintParameterForeground',
      InlayHintKind.type => 'editorInlayHintTypeForeground',
      InlayHintKind.other => 'editorInlayHintForeground',
    };

/// 1:1: `_fillInColors` — the background theme colour ids per [InlayHintKind].
String inlayHintBackgroundColorId(InlayHintKind kind) => switch (kind) {
      InlayHintKind.parameter => 'editorInlayHintParameterBackground',
      InlayHintKind.type => 'editorInlayHintTypeBackground',
      InlayHintKind.other => 'editorInlayHintBackground',
    };

/// Applies inlay hints to a model's line as **real** injected text.
///
/// The layer owns its decorations through `ownerId`, so it can replace or
/// remove them without touching other decoration providers, and every read-back
/// goes through the model's injected-text tree
/// (`Document.getInjectedTextInInterval`) rather than an overlay list.
class InlayHintsInjectionLayer {
  InlayHintsInjectionLayer({required this.document, this.ownerId = 0});

  /// 1:1: `InlayHintsController._MAX_DECORATORS`.
  static const int maxDecorations = 1500;

  /// 1:1: `InlayHintsController._decorationsMetadata` keys — the last applied
  /// decoration ids.
  final List<String> decorationIds = <String>[];

  final Document document;

  /// Decoration owner id; upstream uses the editor's default owner.
  final int ownerId;

  final Map<String, InlayHintDecorationSpec> _metadata =
      <String, InlayHintDecorationSpec>{};

  /// 1:1: the metadata of one applied decoration.
  InlayHintDecorationSpec? decorationMetadata(String decorationId) =>
      _metadata[decorationId];

  /// Builds the planned decorations for [items] without touching the model.
  ///
  /// Mirrors `_updateHintsDecorators`' loop:
  /// `paddingLeft` → whitespace, then every label part (trimmed to
  /// [maximumLength]), then `paddingRight` → whitespace, skipping whole hints
  /// once the line already exceeded [maximumLength] and stopping at
  /// [maxDecorations].
  List<InlayHintDecorationSpec> buildDecorationSpecs({
    required List<InlayHintItem> items,
    required InlayHintLayoutInfo layout,
    int maximumLength = 43,
  }) {
    final List<InlayHintDecorationSpec> specs = <InlayHintDecorationSpec>[];
    final double whitespaceWidthInEm = layout.whitespaceWidthInEm;

    void addInjectedText(
      InlayHintItem item,
      String content,
      int cursorStops,
      Object? attachedData, {
      double? widthInEm,
    }) {
      final bool isAfter =
          item.anchor.direction == InlayHintAnchorDirection.after;
      final ModelDecorationInjectedTextOptions injected =
          ModelDecorationInjectedTextOptions(
        content: content,
        inlineClassNameAffectsLetterSpacing: true,
        cursorStops: cursorStops,
        attachedData: attachedData,
        widthInEm: widthInEm,
      );
      final bool isCollapsed = item.anchor.range.isEmptyRange();
      specs.add(InlayHintDecorationSpec(
        item: item,
        direction: item.anchor.direction,
        content: content,
        cursorStops: cursorStops,
        attachedData: attachedData,
        widthInEm: widthInEm,
        decoration: DecorationSpec(
          range: item.anchor.range,
          options: DecorationOptionsLike(
            description: 'InlayHint',
            showIfCollapsed: isCollapsed,
            collapseOnReplaceEdit: !isCollapsed,
            stickiness: TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
            after: isAfter ? injected : null,
            before: isAfter ? null : injected,
          ),
        ),
      ));
    }

    void addInjectedWhitespace(InlayHintItem item, bool isLast) {
      addInjectedText(
        item,
        '',
        isLast ? InjectedTextCursorStops.right : InjectedTextCursorStops.none,
        inlayHintWhitespaceData,
        widthInEm: whitespaceWidthInEm,
      );
    }

    int currentLine = 0;
    int totalLen = 0;
    for (final InlayHintItem item in items) {
      final int line = item.anchor.range.startLineNumber;
      if (currentLine != line) {
        currentLine = line;
        totalLen = 0;
      }
      if (maximumLength != 0 && totalLen > maximumLength) continue;

      if (item.hint.paddingLeft) addInjectedWhitespace(item, false);

      final List<InlayHintLabelPart> parts = item.hint.parts;
      for (int i = 0; i < parts.length; i++) {
        final bool isLast = i == parts.length - 1;
        String textLabel = parts[i].label;
        totalLen += textLabel.length;
        bool tooLong = false;
        final int over = maximumLength != 0 ? totalLen - maximumLength : 0;
        if (over > 0) {
          final int keep = textLabel.length - over;
          textLabel =
              '${keep <= 0 ? '' : textLabel.substring(0, keep)}\u2026';
          tooLong = true;
        }
        addInjectedText(
          item,
          fixInlayHintSpace(textLabel),
          isLast && !item.hint.paddingRight
              ? InjectedTextCursorStops.right
              : InjectedTextCursorStops.none,
          RenderedInlayHintLabelPart(item, i),
        );
        if (tooLong) break;
      }

      if (item.hint.paddingRight) addInjectedWhitespace(item, true);

      if (specs.length > maxDecorations) break;
    }
    return specs;
  }

  /// 1:1: `_updateHintsDecorators`' decoration swap.
  ///
  /// Upstream only replaces decorations whose range falls inside the updated
  /// ranges; the port replaces every decoration it owns (documented difference:
  /// it keeps the layer reusable without editor range/scroll state).
  List<String> update(
    List<InlayHintItem> items, {
    required InlayHintLayoutInfo layout,
    int maximumLength = 43,
  }) {
    final List<InlayHintDecorationSpec> specs = buildDecorationSpecs(
      items: items,
      layout: layout,
      maximumLength: maximumLength,
    );
    final List<String> newIds = document.deltaDecorations(
      decorationIds,
      <DecorationSpec>[for (final InlayHintDecorationSpec s in specs) s.decoration],
      ownerId,
    );
    decorationIds
      ..clear()
      ..addAll(newIds);
    _metadata.clear();
    for (int i = 0; i < newIds.length && i < specs.length; i++) {
      _metadata[newIds[i]] = specs[i];
    }
    return newIds;
  }

  /// 1:1: `_removeAllDecorations`.
  void removeAllDecorations() {
    if (decorationIds.isEmpty) return;
    document.deltaDecorations(decorationIds, const <DecorationSpec>[], ownerId);
    decorationIds.clear();
    _metadata.clear();
  }

  /// The injected runs of [lineNumber], sorted by column — the model's own
  /// `getLineInjectedText(lineNumber, ownerId)`.
  List<LineInjectedText> injectedTextForLine(int lineNumber) {
    final int startOffset = document.getOffsetAt(lineNumber, 1);
    final int endOffset = startOffset + document.getLineLength(lineNumber);
    final List<ModelDecoration> decorations =
        document.getInjectedTextInInterval(startOffset, endOffset, ownerId);
    return LineInjectedText.fromDecorations(decorations)
        .where((LineInjectedText text) => text.lineNumber == lineNumber)
        .toList(growable: false);
  }

  /// The rendered line: model content with the injected hints applied
  /// (`LineInjectedText.applyInjectedText`).
  String displayTextForLine(int lineNumber) {
    final String content = document.getLineContent(lineNumber);
    final List<LineInjectedText> injected = injectedTextForLine(lineNumber);
    return LineInjectedText.applyInjectedText(content, injected);
  }

  /// The injected-text projection of [lineNumber] — column mapping and
  /// cursor-stop aware offsets.
  InjectedTextProjection projectionForLine(int lineNumber) =>
      InjectedTextProjection(injectedTextForLine(lineNumber));

  /// 1:1: the injected-text hit test the hover / link gesture uses
  /// (`e.target.detail.injectedText?.options.attachedData`): the run at
  /// [outputOffset] of the rendered line, with its attached part.
  InlayHintInjectedTextHit? hitTest({
    required int lineNumber,
    required int outputOffset,
  }) {
    final InjectedTextProjection projection = projectionForLine(lineNumber);
    final InjectedTextAtOffset? at =
        projection.getInjectedTextAtOffset(outputOffset);
    if (at == null) return null;
    final LineInjectedText injected =
        projection.injectedTexts[at.injectedTextIndex];
    final Object? attachedData = injected.options.attachedData;
    if (attachedData is RenderedInlayHintLabelPart) {
      return InlayHintInjectedTextHit(
        injectedText: injected,
        item: attachedData.item,
        part: attachedData,
      );
    }
    // Padding whitespace carries the shared sentinel, so the owning item is
    // recovered from the decoration the run came from: a `before` injection
    // sits on the anchor's start column, an `after` injection on its end
    // column (`DeltaDecorations`' `item.anchor.direction` rule).
    for (final InlayHintDecorationSpec spec in _metadata.values) {
      if (spec.attachedData != inlayHintWhitespaceData) continue;
      final int column = spec.direction == InlayHintAnchorDirection.after
          ? spec.decoration.range.endColumn
          : spec.decoration.range.startColumn;
      final int specLine = spec.direction == InlayHintAnchorDirection.after
          ? spec.decoration.range.endLineNumber
          : spec.decoration.range.startLineNumber;
      if (specLine == lineNumber && column == injected.column) {
        return InlayHintInjectedTextHit(
          injectedText: injected,
          item: spec.item,
          isWhitespace: true,
        );
      }
    }
    return null;
  }

  @override
  String toString() => 'InlayHintsInjectionLayer(owner $ownerId, '
      '${decorationIds.length} decorations)';
}
