// Turns Monaco's CSS font-family list (e.g. "Menlo, Monaco, 'Courier New',
// monospace") into the single primary family plus fallbacks Flutter's
// TextStyle expects.

({String family, List<String> fallback}) resolveMonacoFontFamily(String? css) {
  const String defaultFamily = 'monospace';
  const List<String> defaultFallback = <String>[
    'Menlo',
    'Consolas',
    'Courier New',
    'monospace',
  ];
  if (css == null || css.trim().isEmpty) {
    return (family: defaultFamily, fallback: defaultFallback);
  }
  final List<String> parts = <String>[];
  for (final String raw in css.split(',')) {
    String name = raw.trim();
    if (name.isEmpty) continue;
    if (name.length >= 2 &&
        ((name.startsWith("'") && name.endsWith("'")) ||
            (name.startsWith('"') && name.endsWith('"')))) {
      name = name.substring(1, name.length - 1);
    }
    if (name.isNotEmpty) parts.add(name);
  }
  if (parts.isEmpty) {
    return (family: defaultFamily, fallback: defaultFallback);
  }
  return (family: parts.first, fallback: parts.skip(1).toList());
}
