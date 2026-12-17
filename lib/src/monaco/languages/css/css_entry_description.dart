// Port of `vscode-css-languageservice`'s entry description formatting
// (`lib/umd/languageFacts/entry.js`: `getEntryDescription`,
// `getEntryMarkdownDescription`, `getEntryStringDescription`,
// `getBrowserLabel`, `textToMarkedString`).
//
// The CSS completion and hover services expose upstream documentation for
// properties, values, at-directives and pseudo selectors through
// [cssEntryMarkdownDescription]; the completion data file keeps the raw
// upstream description/status/browsers/references/syntax fields.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'css_completion_data.dart';

/// Upstream browser short names -> labels.
const Map<String, String> cssBrowserNames = <String, String>{
  'E': 'Edge',
  'FF': 'Firefox',
  'S': 'Safari',
  'C': 'Chrome',
  'IE': 'IE',
  'O': 'Opera',
};

String _entryStatusPrefix(String? status) {
  switch (status) {
    case 'experimental':
      return '⚠️ Property is experimental. Be cautious when using it.️\n\n';
    case 'nonstandard':
      return '🚨️ Property is nonstandard. Avoid using it.\n\n';
    case 'obsolete':
      return '🚨️️️ Property is obsolete. Avoid using it.\n\n';
    default:
      return '';
  }
}

/// Upstream `getBrowserLabel`: `["E12","FF49","IE"]` ->
/// `Edge 12, Firefox 49, IE`.
String? cssBrowserLabel(List<String> browsers) {
  if (browsers.isEmpty) return null;
  final List<String> labels = <String>[];
  final RegExp pattern = RegExp(r'([A-Z]+)(\d+)?');
  for (final String browser in browsers) {
    final RegExpMatch? match = pattern.firstMatch(browser);
    if (match == null) continue;
    final String name = match.group(1)!;
    final String? version = match.group(2);
    final String base = cssBrowserNames[name] ?? '';
    labels.add(version == null ? base : '$base $version');
  }
  return labels.join(', ');
}

/// Upstream `textToMarkedString`: escape markdown syntax tokens, then angle
/// brackets.
String cssTextToMarkedString(String text) {
  final String escaped = text.replaceAllMapped(
    RegExp(r'[\\`*_{}\[\]()#+\-.!]'),
    (RegExpMatch match) => '\\${match.group(0)}',
  );
  return escaped.replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}

/// Upstream `getEntryMarkdownDescription`.
///
/// [documentation] maps the upstream `settings?.documentation !== false` knob
/// (property/value documentation text) and [references] maps the
/// `settings?.references !== false` knob.
String cssEntryMarkdownDescription(
  CssDataEntry entry, {
  bool documentation = true,
  bool references = true,
}) {
  final String description = entry.description ?? '';
  if (description.isEmpty) return '';
  String result = '';
  if (documentation) {
    result += _entryStatusPrefix(entry.status);
    result += cssTextToMarkedString(description);
    final String? browserLabel = cssBrowserLabel(entry.browsers);
    if (browserLabel != null) {
      result += '\n\n(${cssTextToMarkedString(browserLabel)})';
    }
    final String? syntax = entry.syntax;
    if (syntax != null && syntax.isNotEmpty) {
      result += '\n\nSyntax: ${cssTextToMarkedString(syntax)}';
    }
  }
  if (references && entry.references.isNotEmpty) {
    if (result.isNotEmpty) result += '\n\n';
    result += entry.references
        .map(
          (CssDataReference reference) =>
              '[${reference.name}](${reference.url})',
        )
        .join(' | ');
  }
  return result;
}

/// Upstream `getEntryMarkdownDescription` for a property value enum entry
/// (value entries carry no status/syntax upstream).
String cssValueMarkdownDescription(
  CssValueData value, {
  bool documentation = true,
  bool references = true,
}) {
  final String description = value.description ?? '';
  if (description.isEmpty) return '';
  String result = '';
  if (documentation) {
    result += cssTextToMarkedString(description);
    final String? browserLabel = cssBrowserLabel(value.browsers);
    if (browserLabel != null) {
      result += '\n\n(${cssTextToMarkedString(browserLabel)})';
    }
  }
  if (references && value.references.isNotEmpty) {
    if (result.isNotEmpty) result += '\n\n';
    result += value.references
        .map(
          (CssDataReference reference) =>
              '[${reference.name}](${reference.url})',
        )
        .join(' | ');
  }
  return result;
}

/// Upstream `getEntryStringDescription` (plaintext documentation).
String cssEntryPlainTextDescription(
  CssDataEntry entry, {
  bool documentation = true,
  bool references = true,
}) {
  final String description = entry.description ?? '';
  if (description.isEmpty) return '';
  String result = '';
  if (documentation) {
    result += _entryStatusPrefix(entry.status);
    result += description;
    final String? browserLabel = cssBrowserLabel(entry.browsers);
    if (browserLabel != null) result += '\n($browserLabel)';
    final String? syntax = entry.syntax;
    if (syntax != null && syntax.isNotEmpty) result += '\n\nSyntax: $syntax';
  }
  if (references && entry.references.isNotEmpty) {
    if (result.isNotEmpty) result += '\n\n';
    result += entry.references
        .map((CssDataReference reference) => '${reference.name}: ${reference.url}')
        .join(' | ');
  }
  return result;
}
