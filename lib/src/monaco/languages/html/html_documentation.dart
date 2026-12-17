// Documentation generation for completion and hover.
//
// Port of `vscode-html-languageservice@5.2.0`'s
// `languageFacts/dataProvider.js#generateDocumentation` plus
// `utils/markup.js#normalizeMarkupContent`:
//
//   * the markdown body is the data entry's description (`normalizeMarkupContent`
//     treats a plain string as markdown), skipped when the caller disabled
//     documentation (`settings.documentation === false`);
//   * references (`[{name, url}]`) are appended after the description,
//     separated by `\n\n` when both exist: `[name](url)` joined with ` | ` for
//     markdown clients, `name: url` joined with a line break for plaintext;
//   * an empty result is `undefined` upstream (no documentation at all).
//
// The upstream `doesSupportMarkdown` flag depends on the client capabilities
// (`completionItem.documentationFormat` / `hover.contentFormat`, markdown
// present). The Monaco HTML worker and VS Code's server both advertise markdown
// (VS Code passes `ClientCapabilities.LATEST`), so [HtmlLanguageService]
// defaults to `supportsMarkdown: true`; `false` reproduces the plaintext
// variant (`kind: 'plaintext'`, `name: url` references).
//
// Pure Dart; no Flutter, no controller, no `Document`.

import 'html_data.dart';

/// Per-request documentation switches (upstream `settings` argument:
/// `{documentation?: boolean, references?: boolean}`).
class HtmlDocumentationOptions {
  const HtmlDocumentationOptions({
    this.documentation = true,
    this.references = true,
  });

  /// Hide descriptions (`settings.documentation !== false` upstream).
  final bool documentation;

  /// Hide reference links (`settings.references !== false` upstream).
  final bool references;

  @override
  String toString() =>
      'HtmlDocumentationOptions(documentation: $documentation, '
      'references: $references)';
}

/// Builds the documentation a completion item / hover shows, or `null` when
/// there is nothing to show (upstream `undefined`).
///
/// [description] is the normalized `MarkupContent` of the data entry (always
/// `markdown` for the default data; `normalizeMarkupContent` maps a plain
/// string to markdown too, so both shapes arrive here already normalized).
/// [references] is the entry's reference list.
HtmlMarkupContent? htmlGenerateDocumentation(
  HtmlMarkupContent? description,
  List<HtmlDataReference> references, {
  HtmlDocumentationOptions options = const HtmlDocumentationOptions(),
  bool supportsMarkdown = true,
}) {
  final StringBuffer buffer = StringBuffer();
  if (description != null && options.documentation) {
    buffer.write(description.value);
  }
  if (references.isNotEmpty && options.references) {
    if (buffer.isNotEmpty) buffer.write('\n\n');
    if (supportsMarkdown) {
      buffer.write(
        references.map((reference) => '[${reference.name}](${reference.url})').join(' | '),
      );
    } else {
      buffer.write(
        references.map((reference) => '${reference.name}: ${reference.url}').join('\n'),
      );
    }
  }
  if (buffer.isEmpty) return null;
  return HtmlMarkupContent(
    supportsMarkdown ? 'markdown' : 'plaintext',
    buffer.toString(),
  );
}

/// Convenience overloads for the three upstream data entry kinds (they share
/// the `description` + `references` fields).
HtmlMarkupContent? htmlTagDocumentation(
  HtmlTagData tag, {
  HtmlDocumentationOptions options = const HtmlDocumentationOptions(),
  bool supportsMarkdown = true,
}) {
  return htmlGenerateDocumentation(
    tag.description,
    tag.references,
    options: options,
    supportsMarkdown: supportsMarkdown,
  );
}

HtmlMarkupContent? htmlAttributeDocumentation(
  HtmlAttributeData attribute, {
  HtmlDocumentationOptions options = const HtmlDocumentationOptions(),
  bool supportsMarkdown = true,
}) {
  return htmlGenerateDocumentation(
    attribute.description,
    attribute.references,
    options: options,
    supportsMarkdown: supportsMarkdown,
  );
}

HtmlMarkupContent? htmlAttributeValueDocumentation(
  HtmlAttributeValueData value, {
  HtmlDocumentationOptions options = const HtmlDocumentationOptions(),
  bool supportsMarkdown = true,
}) {
  return htmlGenerateDocumentation(
    value.description,
    value.references,
    options: options,
    supportsMarkdown: supportsMarkdown,
  );
}

/// Upstream `convertContents` for completion lists: when the client has no
/// markdown support, non-string documentation objects are downgraded to
/// plaintext. (Strings are left as-is; upstream only rewrites objects.)
HtmlMarkupContent? htmlPlaintextDocumentation(HtmlMarkupContent? documentation) {
  if (documentation == null) return null;
  if (documentation.kind == 'plaintext') return documentation;
  return HtmlMarkupContent('plaintext', documentation.value);
}
