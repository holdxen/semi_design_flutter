// Symbol-kind codicons for diff breadcrumb items.
//
// Upstream `CollapsedCodeOverlayWidget` renders a symbol icon before every
// breadcrumb label (`SymbolKinds.toIcon(item.kind)`) and a `chevron-right`
// codicon between items:
//
//   renderIcon(icon), '\u00a0', span(item.name), ...renderIcon(Codicon.chevronRight)
//
// In this port `DocumentSymbol.kind` is the lower-case LSP `SymbolKind` name
// (`class`, `method`, `module`, `enumMember`, ...; see
// `DocumentSymbolProvider` implementations such as JSON's). This file maps
// those names to the same codicon names `SymbolKinds.toIcon` uses.
//
// Upstream falls back to `symbol-property` for an unknown kind. Here the icon
// is simply omitted when the kind is absent or has no mapping: a wrong glyph
// would be more misleading than no glyph, and a malformed provider must never
// break a diff frame. Callers that also render a text label degrade
// gracefully.

import 'package:flutter/widgets.dart';

import '../../codicon/codicon.dart';

/// Normalised LSP `SymbolKind` name -> upstream codicon name.
///
/// Keys are lower-cased with `-`/`_`/spaces removed so `enumMember`,
/// `enum-member` and `enum_member` all resolve.
const Map<String, String> _symbolKindCodicons = <String, String>{
  'file': 'symbol-file',
  'module': 'symbol-module',
  'namespace': 'symbol-namespace',
  'package': 'symbol-package',
  'class': 'symbol-class',
  'method': 'symbol-method',
  'property': 'symbol-property',
  'field': 'symbol-field',
  'constructor': 'symbol-constructor',
  'enum': 'symbol-enum',
  'interface': 'symbol-interface',
  'function': 'symbol-function',
  'variable': 'symbol-variable',
  'constant': 'symbol-constant',
  'string': 'symbol-string',
  'number': 'symbol-number',
  'boolean': 'symbol-boolean',
  'array': 'symbol-array',
  'object': 'symbol-object',
  'key': 'symbol-key',
  'null': 'symbol-null',
  'enummember': 'symbol-enum-member',
  'struct': 'symbol-struct',
  'event': 'symbol-event',
  'operator': 'symbol-operator',
  'typeparameter': 'symbol-type-parameter',
};

/// Maps a [DocumentSymbol.kind] name to its codicon name, or `null` when the
/// kind is missing or unknown.
///
/// The returned name is suitable for [Codicon.byName] /
/// `CodiconIcon.byName`; it matches upstream `SymbolKinds.toIcon` for all 26
/// LSP `SymbolKind`s (e.g. `class` -> `symbol-class`, `enumMember` ->
/// `symbol-enum-member`).
String? symbolKindCodiconName(String? kind) {
  if (kind == null) return null;
  final String normalized = kind.trim().toLowerCase().replaceAll(
    RegExp(r'[\s_-]'),
    '',
  );
  if (normalized.isEmpty) return null;
  return _symbolKindCodicons[normalized];
}

/// Builds the symbol-kind icon for a breadcrumb item, or `null` when the kind
/// is absent, unknown, or the codicon font has no matching glyph.
///
/// Callers put the widget in a `Row` before the item's label. [size] and
/// [color] should match the label's font size / colour so the icon sits on the
/// same baseline as the text.
Widget? buildDiffBreadcrumbKindIcon(
  String? kind, {
  Key? key,
  double size = 14,
  Color? color,
}) {
  final String? name = symbolKindCodiconName(kind);
  if (name == null) return null;
  // `Codicon.byName` resolves aliases and returns null for an unknown name;
  // check it first so a missing mapping degrades to "no icon" instead of an
  // empty placeholder box. `CodiconIcon.byName` is the stable rendering API.
  if (Codicon.byName(name) == null) return null;
  return CodiconIcon.byName(name, key: key, size: size, color: color);
}

/// The `chevron-right` separator upstream draws between breadcrumb items
/// (`renderIcon(Codicon.chevronRight)`).
///
/// Falls back to the `›` text glyph if the codicon is unavailable, so the trail
/// remains readable with an older/trimmed icon font.
Widget buildDiffBreadcrumbSeparator({double size = 14, Color? color}) {
  if (Codicon.byName('chevron-right') == null) {
    return Text(
      '›',
      style: TextStyle(color: color, fontSize: size),
    );
  }
  return CodiconIcon.byName('chevron-right', size: size, color: color);
}
