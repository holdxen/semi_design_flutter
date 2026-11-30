// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/word_highlighter/browser/highlightDecorations.ts
// (106 lines). Translated 1:1. Do not refactor.
//
// Adaptations: color registry / theming / ModelDecorationOptions are local
// carriers because those layers are only partially ported.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' show localize;
import '../../../common/languages.dart' show DocumentHighlightKind;
import '../../../common/model.dart'
    show MinimapPosition, OverviewRulerLane, TrackedRangeStickiness;

/// 1:1: `ColorIdentifier` carrier.
typedef ColorIdentifier = String;

/// 1:1: registered color ids (observable for replay).
class HighlightDecorationsColors {
  static final List<ColorIdentifier> _registered = <ColorIdentifier>[];

  static List<ColorIdentifier> get registered {
    // Force the top-level registration closure before exposing the list.
    final Object? init = _registration;
    return _registered;
  }
  static const ColorIdentifier activeContrastBorder = 'activeContrastBorder';
  static const ColorIdentifier editorSelectionHighlight =
      'editorSelectionHighlight';
  static const ColorIdentifier minimapSelectionOccurrenceHighlight =
      'minimapSelectionOccurrenceHighlight';
  static const ColorIdentifier overviewRulerSelectionHighlightForeground =
      'overviewRulerSelection';
}

ColorIdentifier _registerColor(
  ColorIdentifier id,
  Object defaults,
  String description, [
  bool? needTransparency,
]) {
  HighlightDecorationsColors._registered.add(id);
  return id;
}

Object _themeColorFromId(ColorIdentifier id) => id;

void _registerThemingParticipant(Object participant) {}

/// 1:1: `IModelDecorationOptions` carrier.
class ModelDecorationOptions {
  ModelDecorationOptions({
    required this.description,
    required this.className,
    this.stickiness,
    this.overviewRuler,
    this.minimap,
  });
  final String description;
  final String className;
  final int? stickiness;
  final Map<String, Object?>? overviewRuler;
  final Map<String, Object?>? minimap;
}

late final ColorIdentifier _wordHighlightBackground;
late final ColorIdentifier _wordHighlightBorder;
late final ColorIdentifier _overviewRulerWordHighlightForeground;
late final ColorIdentifier _overviewRulerWordHighlightStrongForeground;
late final ColorIdentifier _overviewRulerWordHighlightTextForeground;

// ignore: unused_element
final Object? _registration = () {
  _wordHighlightBackground = _registerColor(
    'editor.wordHighlightBackground',
    <String, Object?>{
      'dark': '#575757B8',
      'light': '#57575740',
      'hcDark': null,
      'hcLight': null,
    },
    localize('wordHighlight',
        'Background color of a symbol during read-access, like reading a variable. The color must not be opaque so as not to hide underlying decorations.'),
    true,
  );
  _registerColor(
    'editor.wordHighlightStrongBackground',
    <String, Object?>{
      'dark': '#004972B8',
      'light': '#0e639c40',
      'hcDark': null,
      'hcLight': null,
    },
    localize('wordHighlightStrong',
        'Background color of a symbol during write-access, like writing to a variable. The color must not be opaque so as not to hide underlying decorations.'),
    true,
  );
  _registerColor(
    'editor.wordHighlightTextBackground',
    _wordHighlightBackground,
    localize('wordHighlightText',
        'Background color of a textual occurrence for a symbol. The color must not be opaque so as not to hide underlying decorations.'),
    true,
  );
  _wordHighlightBorder = _registerColor(
    'editor.wordHighlightBorder',
    <String, Object?>{
      'light': null,
      'dark': null,
      'hcDark': HighlightDecorationsColors.activeContrastBorder,
      'hcLight': HighlightDecorationsColors.activeContrastBorder,
    },
    localize('wordHighlightBorder',
        'Border color of a symbol during read-access, like reading a variable.'),
  );
  _registerColor(
    'editor.wordHighlightStrongBorder',
    <String, Object?>{
      'light': null,
      'dark': null,
      'hcDark': HighlightDecorationsColors.activeContrastBorder,
      'hcLight': HighlightDecorationsColors.activeContrastBorder,
    },
    localize('wordHighlightStrongBorder',
        'Border color of a symbol during write-access, like writing to a variable.'),
  );
  _registerColor(
    'editor.wordHighlightTextBorder',
    _wordHighlightBorder,
    localize('wordHighlightTextBorder',
        'Border color of a textual occurrence for a symbol.'),
  );
  _overviewRulerWordHighlightForeground = _registerColor(
    'editorOverviewRuler.wordHighlightForeground',
    '#A0A0A0CC',
    localize('overviewRulerWordHighlightForeground',
        'Overview ruler marker color for symbol highlights. The color must not be opaque so as not to hide underlying decorations.'),
    true,
  );
  _overviewRulerWordHighlightStrongForeground = _registerColor(
    'editorOverviewRuler.wordHighlightStrongForeground',
    '#C0A0C0CC',
    localize('overviewRulerWordHighlightStrongForeground',
        'Overview ruler marker color for write-access symbol highlights. The color must not be opaque so as not to hide underlying decorations.'),
    true,
  );
  _overviewRulerWordHighlightTextForeground = _registerColor(
    'editorOverviewRuler.wordHighlightTextForeground',
    HighlightDecorationsColors.overviewRulerSelectionHighlightForeground,
    localize('overviewRulerWordHighlightTextForeground',
        'Overview ruler marker color of a textual occurrence for a symbol. The color must not be opaque so as not to hide underlying decorations.'),
    true,
  );
  _registerThemingParticipant((Object theme, Object collector) {});
  return null;
}();

Map<String, Object?> _overviewRuler(Object color) => <String, Object?>{
      'color': _themeColorFromId(color as ColorIdentifier),
      'position': OverviewRulerLane.Center,
    };
Map<String, Object?> _minimap() => <String, Object?>{
      'color': _themeColorFromId(
          HighlightDecorationsColors.minimapSelectionOccurrenceHighlight),
      'position': MinimapPosition.Inline,
    };

final ModelDecorationOptions _WRITE_OPTIONS = ModelDecorationOptions(
  description: 'word-highlight-strong',
  stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
  className: 'wordHighlightStrong',
  overviewRuler:
      _overviewRuler(_overviewRulerWordHighlightStrongForeground),
  minimap: _minimap(),
);
final ModelDecorationOptions _TEXT_OPTIONS = ModelDecorationOptions(
  description: 'word-highlight-text',
  stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
  className: 'wordHighlightText',
  overviewRuler: _overviewRuler(_overviewRulerWordHighlightTextForeground),
  minimap: _minimap(),
);
final ModelDecorationOptions _SELECTION_HIGHLIGHT_OPTIONS =
    ModelDecorationOptions(
  description: 'selection-highlight-overview',
  stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
  className: 'selectionHighlight',
  overviewRuler: _overviewRuler(HighlightDecorationsColors
      .overviewRulerSelectionHighlightForeground),
  minimap: _minimap(),
);
final ModelDecorationOptions _SELECTION_HIGHLIGHT_OPTIONS_NO_OVERVIEW =
    ModelDecorationOptions(
  description: 'selection-highlight',
  stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
  className: 'selectionHighlight',
);
final ModelDecorationOptions _REGULAR_OPTIONS = ModelDecorationOptions(
  description: 'word-highlight',
  stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
  className: 'wordHighlight',
  overviewRuler: _overviewRuler(_overviewRulerWordHighlightForeground),
  minimap: _minimap(),
);

/// 1:1: `getHighlightDecorationOptions(kind)`.
ModelDecorationOptions getHighlightDecorationOptions(int? kind) {
  HighlightDecorationsColors.registered;
  if (kind == DocumentHighlightKind.Write) {
    return _WRITE_OPTIONS;
  } else if (kind == DocumentHighlightKind.Text) {
    return _TEXT_OPTIONS;
  }
  return _REGULAR_OPTIONS;
}

/// 1:1: `getSelectionHighlightDecorationOptions(hasSemanticHighlights)`.
ModelDecorationOptions getSelectionHighlightDecorationOptions(
        bool hasSemanticHighlights) {
  HighlightDecorationsColors.registered;
  return hasSemanticHighlights
      ? _SELECTION_HIGHLIGHT_OPTIONS_NO_OVERVIEW
      : _SELECTION_HIGHLIGHT_OPTIONS;
}
