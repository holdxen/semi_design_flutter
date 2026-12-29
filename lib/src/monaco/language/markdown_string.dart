// `MarkdownString` / `IMarkdownString` model
// (`src/vs/base/common/htmlContent.ts:16-90`).
//
// Upstream `IMarkdownString` carries rendering flags next to its `value`:
//
// ```ts
// export interface IMarkdownString {
//   readonly value: string;
//   readonly isTrusted?: boolean | MarkdownStringTrustedOptions;
//   readonly supportThemeIcons?: boolean;
//   readonly supportHtml?: boolean;
//   /** @internal */
//   readonly supportAlertSyntax?: boolean;
//   readonly baseUri?: UriComponents;
//   uris?: { [href: string]: UriComponents };
// }
// ```
//
// The constructor default is `isTrustedOrOptions = false`
// (`htmlContent.ts:51-69`): a boolean argument sets `supportThemeIcons`,
// `supportHtml` and `supportAlertSyntax` to `false`; an options object
// defaults each flag to `false` and `isTrusted` to `undefined` (false when
// read with `?? false`, e.g. `markdownRenderer.ts:773`).
//
// The port keeps `isTrusted` as a plain `bool` (upstream also accepts
// `MarkdownStringTrustedOptions`, which stores the enabled commands; the
// markdown renderer itself only tests truthiness: `markdown.isTrusted`, so a
// non-empty options object is equivalent to `true` for this renderer).
// `baseUri` and `uris` are carried for parity; the span renderer only uses
// `baseUri != null` to allow relative link targets (`domSanitize.ts:120-137`
// `allowRelativePaths`).
class MonacoMarkdownString {
  const MonacoMarkdownString(
    this.value, {
    bool? isTrusted,
    this.supportThemeIcons = false,
    this.supportHtml = false,
    this.supportAlertSyntax = false,
    this.baseUri,
    this.uris,
  }) : isTrusted = isTrusted ?? false;

  /// `IMarkdownString.value`.
  final String value;

  /// `IMarkdownString.isTrusted` (`?? false` when absent).
  final bool isTrusted;

  /// `IMarkdownString.supportThemeIcons`, default `false`
  /// (`htmlContent.ts:61`).
  final bool supportThemeIcons;

  /// `IMarkdownString.supportHtml`, default `false` (`htmlContent.ts:60`).
  final bool supportHtml;

  /// `IMarkdownString.supportAlertSyntax`, default `false`
  /// (`htmlContent.ts:62`, marked `/** @internal */`).
  final bool supportAlertSyntax;

  /// `IMarkdownString.baseUri` (`UriComponents` in upstream; the port keeps
  /// the URI string).
  final String? baseUri;

  /// `IMarkdownString.uris` (`{ [href: string]: UriComponents }`; the port
  /// keeps the raw serialized URI strings).
  final Map<String, String>? uris;

  /// A copy with selected flags replaced (the port has no `appendText` /
  /// `appendMarkdown` builders yet; `value` is immutable like the fields of
  /// `IMarkdownString`).
  MonacoMarkdownString copyWith({
    String? value,
    bool? isTrusted,
    bool? supportThemeIcons,
    bool? supportHtml,
    bool? supportAlertSyntax,
    String? baseUri,
    Map<String, String>? uris,
  }) => MonacoMarkdownString(
    value ?? this.value,
    isTrusted: isTrusted ?? this.isTrusted,
    supportThemeIcons: supportThemeIcons ?? this.supportThemeIcons,
    supportHtml: supportHtml ?? this.supportHtml,
    supportAlertSyntax: supportAlertSyntax ?? this.supportAlertSyntax,
    baseUri: baseUri ?? this.baseUri,
    uris: uris ?? this.uris,
  );

  @override
  bool operator ==(Object other) =>
      other is MonacoMarkdownString &&
      other.value == value &&
      other.isTrusted == isTrusted &&
      other.supportThemeIcons == supportThemeIcons &&
      other.supportHtml == supportHtml &&
      other.supportAlertSyntax == supportAlertSyntax &&
      other.baseUri == baseUri;

  @override
  int get hashCode => Object.hash(
    value,
    isTrusted,
    supportThemeIcons,
    supportHtml,
    supportAlertSyntax,
    baseUri,
  );

  @override
  String toString() => 'MonacoMarkdownString($value)';
}
