import '../../../src/monaco/editor/common/config/editor_options.dart'
    show
        EditorLayoutInfo,
        EditorLayoutInfoComputer,
        EditorMinimapOptions,
        EditorOption,
        EditorPaddingOptions,
        IComputedEditorOptions,
        InternalEditorRenderLineNumbersOptions,
        InternalEditorScrollbarOptions;
import '../../../src/monaco/platform/accessibility/common/accessibility.dart'
    show AccessibilitySupport;
import '../controller/monaco_editor_options.dart';

/// Adapter that lets the 1:1 ported `EditorLayoutInfoComputer.computeLayout`
/// drive the Flutter widget's geometry.
///
/// Monaco computes the gutter (glyph margin + line numbers + decorations),
/// content origin, minimap and overview-ruler rectangles from the resolved
/// editor options plus the measured font. The Flutter layer previously used
/// hand-written constants; this adapter maps `MonacoEditorOptions` onto the
/// engine's computed option slots so both share one formula.
class MonacoEditorLayout {
  const MonacoEditorLayout._();

  static EditorLayoutInfo compute({
    required MonacoEditorOptions options,
    required double viewportWidth,
    required double viewportHeight,
    required double lineHeight,
    required double typicalHalfwidthCharacterWidth,
    required double maxDigitWidth,
    required int lineCount,
    required int lineNumbersDigitCount,
    double pixelRatio = 1.0,
    String Function(int lineNumber)? lineNumberRenderer,
  }) {
    final Map<int, Object?> values = <int, Object?>{
      EditorOption.wordWrap: 'off',
      EditorOption.wordWrapOverride1: 'inherit',
      EditorOption.wordWrapOverride2: 'inherit',
      EditorOption.wordWrapColumn: 80,
      EditorOption.wordWrapIndicator: false,
      EditorOption.glyphMargin: options.glyphMargin,
      EditorOption.lineNumbers: InternalEditorRenderLineNumbersOptions(
        options.showLineNumbers ? 1 : 0,
        lineNumberRenderer,
      ),
      EditorOption.lineNumbersMinChars: options.lineNumbersMinChars,
      EditorOption.scrollBeyondLastLine: false,
      EditorOption.padding: EditorPaddingOptions(
        top: options.padding,
        bottom: options.padding,
      ),
      // `maxColumn` is the minimap's width cap; the widget exposes the same
      // value as `minimapWidth`, with minimapCharWidth = 1.
      EditorOption.minimap: EditorMinimapOptions(
        enabled: options.showMinimap,
        side: 'right',
        size: 'proportional',
        showSlider: 'mouseover',
        renderCharacters: false,
        maxColumn: options.minimapWidth,
        scale: 1,
      ),
      EditorOption.scrollbar: const InternalEditorScrollbarOptions(
        arrowSize: 11,
        verticalHasArrows: false,
        horizontalScrollbarSize: 10,
        verticalScrollbarSize: 14,
      ),
      EditorOption.folding: true,
      EditorOption.showFoldingControls: 'mouseover',
      EditorOption.lineDecorationsWidth: options.lineDecorationsWidth,
      EditorOption.accessibilitySupport: AccessibilitySupport.Disabled,
    };

    return EditorLayoutInfoComputer.computeLayout(
      _WidgetComputedEditorOptions(values),
      memory: null,
      outerWidth: viewportWidth,
      outerHeight: viewportHeight,
      isDominatedByLongLines: false,
      lineHeight: lineHeight,
      viewLineCount: lineCount,
      lineNumbersDigitCount: lineNumbersDigitCount,
      typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
      maxDigitWidth: maxDigitWidth,
      pixelRatio: pixelRatio,
      glyphMarginDecorationLaneCount: 1,
    );
  }
}

class _WidgetComputedEditorOptions implements IComputedEditorOptions {
  _WidgetComputedEditorOptions(this._values);

  final Map<int, Object?> _values;

  @override
  Object? get(Object id) => id is int ? _values[id] : null;
}
