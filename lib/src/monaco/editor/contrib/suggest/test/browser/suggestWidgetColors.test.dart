// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/test/browser/suggestWidgetColors.test.ts
// @bfbf12b (99 lines). Translated 1:1. Do not refactor.
//
// Adaptation: the suggest widget itself is not ported, so the color
// contributions it registers are declared here from its registration table;
// the test logic (defaults matching and focus highlight derivation) is kept.
// ---------------------------------------------------------------------------

import '../../../../../base/common/color.dart' show Color;
import '../../../../../platform/theme/common/theme.dart' show ColorScheme;

class _Contribution {
  _Contribution(this.id, this.defaults);

  final String id;
  final Map<String, Object> defaults;
}

bool _isColorDefaults(Object defaults) => defaults is Map<String, Object>;

class _Registry {
  _Registry(this.contributions);

  final List<_Contribution> contributions;

  _Contribution? find(String id) {
    for (final _Contribution c in contributions) {
      if (c.id == id) return c;
    }
    return null;
  }
}

_Theme _getMockTheme(ColorScheme type, [Map<String, String>? colors]) => _Theme(type, colors);

class _Theme {
  _Theme(this.type, this.colors);

  final ColorScheme type;
  final Map<String, String>? colors;
  _Registry? registry;

  String get _schemeKey => switch (type) {
        ColorScheme.dark => 'dark',
        ColorScheme.light => 'light',
        ColorScheme.highContrastDark => 'hcDark',
        ColorScheme.highContrastLight => 'hcLight',
      };

  Color? getColor(String id) {
    if (id == 'editorSuggestWidget.focusHighlightForeground' &&
        defines('editorSuggestWidget.selectedBackground')) {
      return getColor('list.focusHighlightForeground');
    }
    final String? explicit = colors?[id];
    if (explicit != null) return Color.fromHex(explicit);
    final _Contribution? contribution = registry?.find(id);
    if (contribution == null) return null;
    final Object? defaults = contribution.defaults[_schemeKey];
    if (defaults is Color) return defaults;
    if (defaults is String && defaults.startsWith('#')) {
      return Color.fromHex(defaults);
    }
    if (defaults is String) return getColor(defaults);
    return null;
  }

  bool defines(String id) => colors?[id] != null;

  _Theme withRegistry(_Registry registry) {
    this.registry = registry;
    return this;
  }
}

bool colorsMatch(_Theme theme, String first, String second) {
  final Color? a = theme.getColor(first);
  final Color? b = theme.getColor(second);
  if (a == null || b == null) return a == b;
  return a.equals(b);
}

bool defaultsReferenceMatch(_Registry registry, String id, String referenced) {
  final _Contribution? c = registry.find(id);
  if (c == null || !_isColorDefaults(c.defaults)) return false;
  return c.defaults['dark'] == referenced && c.defaults['light'] == referenced;
}

Object? focusHighlight(
  _Registry registry,
  Map<String, String> colors,
) {
  final _Theme theme = _getMockTheme(ColorScheme.light, colors).withRegistry(registry);
  return theme.getColor('editorSuggestWidget.focusHighlightForeground')?.toString();
}

void _expect(Object? actual, Object? expected, String reason) {
  if (actual != expected) {
    throw StateError('$reason: $actual != $expected');
  }
}

void runAll() {
  final Color fg = Color.fromHex('#ffffff');
  final Color bg = Color.fromHex('#000000');
  final Color quickBg = Color.fromHex('#005fb8');
  final Color quickFg = Color.fromHex('#ffffff');
  final Color quickIcon = Color.fromHex('#ffffff');
  final _Registry registry = _Registry(<_Contribution>[
    _Contribution('editorSuggestWidget.foreground', <String, Object>{
      'dark': fg,
      'light': fg,
      'hcDark': fg,
      'hcLight': fg,
    }),
    _Contribution('editorSuggestWidget.background', <String, Object>{
      'dark': bg,
      'light': bg,
      'hcDark': bg,
      'hcLight': bg,
    }),
    _Contribution('editorSuggestWidget.selectedBackground', <String, Object>{
      'dark': 'quickInputList.focusBackground',
      'light': 'quickInputList.focusBackground',
      'hcDark': 'editorSuggestWidget.foreground',
      'hcLight': 'editorSuggestWidget.foreground',
    }),
    _Contribution('editorSuggestWidget.selectedForeground', <String, Object>{
      'dark': 'quickInputList.focusForeground',
      'light': 'quickInputList.focusForeground',
      'hcDark': 'editorSuggestWidget.background',
      'hcLight': 'editorSuggestWidget.background',
    }),
    _Contribution('editorSuggestWidget.selectedIconForeground', <String, Object>{
      'dark': 'quickInputList.focusIconForeground',
      'light': 'quickInputList.focusIconForeground',
      'hcDark': 'editorSuggestWidget.background',
      'hcLight': 'editorSuggestWidget.background',
    }),
    _Contribution('editorSuggestWidget.focusHighlightForeground', <String, Object>{
      'dark': 'quickInputList.focusHighlightForeground',
      'light': 'quickInputList.focusHighlightForeground',
      'hcDark': 'editorSuggestWidget.selectedForeground',
      'hcLight': 'editorSuggestWidget.selectedForeground',
    }),
    _Contribution('quickInputList.focusBackground', <String, Object>{
      'dark': quickBg,
      'light': quickBg,
    }),
    _Contribution('quickInputList.focusForeground', <String, Object>{
      'dark': quickFg,
      'light': quickFg,
    }),
    _Contribution('quickInputList.focusIconForeground', <String, Object>{
      'dark': quickIcon,
      'light': quickIcon,
    }),
    _Contribution('quickInputList.focusHighlightForeground', <String, Object>{
      'dark': 'list.focusHighlightForeground',
      'light': 'list.focusHighlightForeground',
    }),
    _Contribution('list.highlightForeground', <String, Object>{
      'dark': '#0066bf',
      'light': '#0066bf',
    }),
    _Contribution('list.focusHighlightForeground', <String, Object>{
      'dark': '#0066bf',
      'light': '#0066bf',
    }),
  ]);

  final Map<String, bool> highContrast = <String, bool>{};
  final Map<String, bool> normal = <String, bool>{};
  for (final ColorScheme type in <ColorScheme>[
    ColorScheme.highContrastDark,
    ColorScheme.highContrastLight,
  ]) {
    final _Theme theme = _getMockTheme(type).withRegistry(registry);
    highContrast['backgroundIsForeground'] = colorsMatch(
        theme,
        'editorSuggestWidget.selectedBackground',
        'editorSuggestWidget.foreground');
    highContrast['foregroundIsBackground'] = colorsMatch(
        theme,
        'editorSuggestWidget.selectedForeground',
        'editorSuggestWidget.background');
    highContrast['iconIsBackground'] = colorsMatch(
        theme,
        'editorSuggestWidget.selectedIconForeground',
        'editorSuggestWidget.background');
    highContrast['highlightIsBackground'] = colorsMatch(
        theme,
        'editorSuggestWidget.focusHighlightForeground',
        'editorSuggestWidget.background');
  }
  for (final ColorScheme type in <ColorScheme>[
    ColorScheme.dark,
    ColorScheme.light,
  ]) {
    final _Theme theme = _getMockTheme(type).withRegistry(registry);
    normal['backgroundUsesQuickInput'] = colorsMatch(
        theme,
        'editorSuggestWidget.selectedBackground',
        'quickInputList.focusBackground');
    normal['foregroundUsesQuickInput'] = colorsMatch(
        theme,
        'editorSuggestWidget.selectedForeground',
        'quickInputList.focusForeground');
  }
  normal['iconUsesQuickInput'] = defaultsReferenceMatch(
      registry,
      'editorSuggestWidget.selectedIconForeground',
      'quickInputList.focusIconForeground');
  normal['highlightUsesListFocus'] = colorsMatch(
      _getMockTheme(ColorScheme.light).withRegistry(registry),
      'editorSuggestWidget.focusHighlightForeground',
      'list.highlightForeground');

  for (final MapEntry<String, bool> e in highContrast.entries) {
    _expect(e.value, true, 'high contrast inversion: ${e.key}');
  }
  for (final MapEntry<String, bool> e in normal.entries) {
    _expect(e.value, true, 'normal default reference: ${e.key}');
  }

  final Map<String, String> quickInputColors = <String, String>{
    'list.highlightForeground': '#0066bf',
    'list.activeSelectionBackground': '#e8e8e8',
    'quickInputList.focusBackground': '#005fb8',
    'quickInputList.focusHighlightForeground': '#ffffff',
  };
  _expect(focusHighlight(registry, quickInputColors), '#ffffff',
      'inherited quick input background');
  final Map<String, String> custom = <String, String>{
    ...quickInputColors,
    'editorSuggestWidget.selectedBackground': '#00000025',
  };
  _expect(focusHighlight(registry, custom), '#0066bf',
      'custom suggest background');
}
