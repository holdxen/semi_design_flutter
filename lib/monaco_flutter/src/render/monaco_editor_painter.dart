import 'layers/bracket_pairs_layer.dart';
import 'layers/current_line_layer.dart';
import 'layers/decoration_layer.dart';
import 'layers/find_highlight_layer.dart';
import 'layers/gutter_layer.dart';
import 'layers/ghost_text_layer.dart';
import 'layers/hover_layer.dart';
import 'layers/indent_guides_layer.dart';
import 'layers/inlay_hints_layer.dart';
import 'layers/layer.dart';
import 'layers/minimap_layer.dart';
import 'layers/overview_ruler_layer.dart';
import 'layers/selection_cursor_layer.dart';
import 'layers/selection_handles_layer.dart';
import 'layers/sticky_scroll_layer.dart';
import 'layers/suggest_layer.dart';
import 'layers/text_layer.dart';
import 'layers/whitespace_layer.dart';

/// Composes the ordered set of [MonacoLayer]s that make up one editor frame.
///
/// Order matters: the current-line highlight sits beneath glyphs, the gutter
/// paints over it on the left, and the caret/minimap paint on top.
class MonacoEditorPainter {
  MonacoEditorPainter({List<MonacoLayer>? layers})
      : layers = layers ?? defaultLayers();

  final List<MonacoLayer> layers;

  void paint(MonacoPaintContext ctx) {
    for (final MonacoLayer layer in layers) {
      layer.paint(ctx);
    }
  }

  static List<MonacoLayer> defaultLayers() => const <MonacoLayer>[
        CurrentLineLayer(),
        DecorationLayer(),
        IndentGuidesLayer(),
        BracketPairsLayer(),
        FindHighlightLayer(),
        SelectionLayer(),
        TextLayer(),
        WhitespaceLayer(),
        InlayHintsLayer(),
        GutterLayer(),
        CursorLayer(),
        GhostTextLayer(),
        StickyScrollLayer(),
        MinimapLayer(),
        OverviewRulerLayer(),
        HoverLayer(),
        SuggestLayer(),
        SelectionHandlesLayer(),
      ];
}
