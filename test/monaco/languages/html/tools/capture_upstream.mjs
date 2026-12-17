#!/usr/bin/env node
// Captures canonical upstream HTML language-feature behavior for the Dart HTML
// language core tests.
//
// Upstream: Monaco 0.57.0 (`src/languages/features/html` + `src/languages/
// definitions/html`) drives `vscode-html-languageservice@5.2.0` from the
// Monaco checkout's `node_modules`; the same package is used by VS Code's
// `extensions/html-language-features/server`. This script calls that
// implementation directly (the package the HTML worker uses) and writes the
// observed results to `../reference/upstream_html_reference.json`.
//
// Usage (from anywhere):
//   node test/monaco/languages/html/tools/capture_upstream.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_upstream.mjs
//
// The resulting JSON is committed as test data; Dart tests never run Node and
// never call the upstream implementation. All coordinates in the reference
// are 1-based (Monaco/Flutter convention); upstream LSP coordinates are
// 0-based and are shifted by +1 when captured.
//
// The capture intentionally records only cases the Dart core claims:
//   * scanner token streams (default state and the parser's
//     `emitPseudoCloseTags: true` mode);
//   * the `parseHTMLDocument` node tree (tag/attributes/offsets/closed flags);
//   * hierarchical (`findDocumentSymbols2`) and flat (`findDocumentSymbols`)
//     symbols;
//   * folding ranges (with and without `rangeLimit`);
//   * document links with `documentContext: null` (what the Monaco HTML worker
//     passes: `findDocumentLinks(document, null! /*TODO*/)`) and with the
//     VS Code server `getDocumentContext` resolution;
//   * the default-data-provider void-element list and the
//     `HTMLDataManager.isPathAttribute` tag/attribute table
//     (`lib/umd/languageFacts/dataManager.js`), which the Dart core transcribes.
//
// Upstream HTML has no validation API (`vscode-html-languageservice` exposes
// no `doValidation`; VS Code's `extensions/html-language-features/server/src/
// modes/htmlMode.ts` implements no `doValidation`, only the embedded CSS/JS
// modes validate). The Dart HTML validation in this repo is therefore a
// documented extension, tested with source-derived expectations instead of
// reference parity (see `meta.notes`).

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const ls = require('vscode-html-languageservice');
const htmlServicePkg = require('vscode-html-languageservice/package.json');
const checkoutPkg = require(path.join(checkout, 'package.json'));
const { TextDocument, TokenType, ScannerState, FoldingRangeKind } = ls;
const URI = require('vscode-uri').URI;
const Utils = require('vscode-uri').Utils;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_html_reference.json'
);

// Monaco `htmlDefaults.options.data` (src/languages/features/html/register.ts,
// Monaco 0.57): `{ useDefaultDataProvider: true }`. The parser, folding and
// link services all resolve void elements / path attributes through that data.
const service = ls.getLanguageService({ useDefaultDataProvider: true });

function createDocument(text, uri = 'file:///test.html', languageId = 'html') {
  return TextDocument.create(uri, languageId, 1, text);
}

function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}

function positionFromLsp(p) {
  return [p.line + 1, p.character + 1];
}

// ---------------------------------------------------------------------------
// Data transcribed from the upstream data manager / language facts.
// ---------------------------------------------------------------------------

function captureData() {
  // `HTMLDataManager.getVoidElements('html')` for the default data provider
  // (sorted with `.sort()`, i.e. code-unit order, like `holeElements` in
  // `isVoidElement`'s binary search).
  const voidTags = [];
  for (const tag of ls.getDefaultHTMLDataProvider().provideTags()) {
    if (tag.void) voidTags.push(tag.name);
  }
  voidTags.sort();
  // `PATH_TAG_AND_ATTR` is module-private in
  // `lib/umd/languageFacts/dataManager.js`; the table is transcribed (see the
  // file header). Values are normalized to arrays for the Dart side.
  const pathTagAndAttr = {
    a: ['href'],
    area: ['href'],
    body: ['background'],
    blockquote: ['cite'],
    del: ['cite'],
    form: ['action'],
    frame: ['src', 'longdesc'],
    img: ['src', 'longdesc'],
    ins: ['cite'],
    link: ['href'],
    object: ['data'],
    q: ['cite'],
    script: ['src'],
    audio: ['src'],
    button: ['formaction'],
    command: ['icon'],
    embed: ['src'],
    html: ['manifest'],
    input: ['src', 'formaction'],
    source: ['src'],
    track: ['src'],
    video: ['src', 'poster'],
  };
  return { voidElements: voidTags, pathTagAndAttr };
}

// ---------------------------------------------------------------------------
// Scanner.
// ---------------------------------------------------------------------------

const J = (...lines) => lines.join('\n');

const SCANNER_CASES = [
  ['empty', ''],
  ['content', 'hello world'],
  ['basic_tags', '<div><span>x</span></div>'],
  ['attributes', '<div class="a" id=b data-x>y</div>'],
  ['quoted_attribute', '<input type="text" value=\'v\'>'],
  ['unquoted_attribute', '<a href=index.html>link</a>'],
  ['valueless_attribute', '<input disabled>'],
  ['self_close', '<br/><img src="a.png"/>'],
  ['void_no_close', '<br><hr><img src=x>'],
  ['comment', '<!-- a comment -->'],
  ['multiline_comment', '<!--\nmulti\nline\n-->'],
  ['doctype', '<!DOCTYPE html><html></html>'],
  ['doctype_no_end', '<!doctype html'],
  ['unclosed_comment', '<!-- open\nmore'],
  ['script', '<script>var x = 1;</script>'],
  ['script_attributes', '<script type="text/javascript" src="a.js">x()</script>'],
  ['script_type_module', '<script type="module">import "x";</script>'],
  ['script_type_text_html', '<script type="text/html"><div></div></script>'],
  ['script_with_comment', '<script><!--\nvar x = 1;\n--></script>'],
  ['script_embedded_script', '<script><!--<script>x</script>--></script>'],
  ['style', '<style>a { color: red; }</style>'],
  ['style_type', '<style type="text/css">.a{}</style>'],
  ['unclosed_start_tag', '<div'],
  ['unterminated_attribute', '<div class="x'],
  ['nested_angle', '<div <span>x</span>'],
  ['end_tag_whitespace', '</ div>'],
  ['stray_bracket', '< > '],
  ['attr_value_with_slash', '<foo bar=http://foo/>'],
  ['entities', '<p>&amp; &lt; &nbsp;</p>'],
  ['crlf', '<div>\r\n  <span>x</span>\r\n</div>\r\n'],
  ['emoji', '<div title="😀">😀</div>'],
  ['missing_start_tag_name', '< >'],
  ['missing_end_tag_name', '</>'],
  ['unquoted_value_before_self_close', '<br class=x/>'],
  ['attribute_no_space', '<div class="a"id="b">'],
  ['process_instruction', '<?xml version="1.0" encoding="utf-8"?>'],
  ['cdata_like', '<div><![CDATA[x]]></div>'],
  ['comment_short', '<!-->'],
  ['doctype_html5', '<!DOCTYPE html>'],
  ['script_end_with_space', '<script>x</script >'],
  ['style_end_with_space', '<style>.a{}</style >'],
  ['end_tag_name_expected', '</->'],
  ['closing_bracket_expected', '</div x>'],
];

function tokenName(type) {
  for (const [name, value] of Object.entries(TokenType)) {
    if (value === type) return name;
  }
  throw new Error(`unknown TokenType ${type}`);
}

function scannerStateName(state) {
  for (const [name, value] of Object.entries(ScannerState)) {
    if (value === state) return name;
  }
  throw new Error(`unknown ScannerState ${state}`);
}

function captureScannerVariant(name, text, emitPseudoCloseTags) {
  const scanner = service.createScanner(text, 0, ScannerState.WithinContent, emitPseudoCloseTags);
  const tokens = [];
  let token = scanner.scan();
  while (token !== TokenType.EOS) {
    tokens.push({
      type: tokenName(token),
      offset: scanner.getTokenOffset(),
      length: scanner.getTokenLength(),
      text: scanner.getTokenText(),
      error: scanner.getTokenError() ?? null,
      stateAfter: scannerStateName(scanner.getScannerState()),
    });
    if (tokens.length > 500) {
      throw new Error(`scanner did not terminate for ${name}`);
    }
    token = scanner.scan();
  }
  return { name, text, emitPseudoCloseTags, tokens };
}

function captureScanner() {
  const result = [];
  for (const [name, text] of SCANNER_CASES) {
    result.push(captureScannerVariant(name, text, false));
    result.push(captureScannerVariant(`${name}_pseudo`, text, true));
  }
  return result;
}

// ---------------------------------------------------------------------------
// Parser.
// ---------------------------------------------------------------------------

function nodeToJson(node) {
  const out = {
    tag: node.tag ?? null,
    start: node.start,
    startTagEnd: node.startTagEnd ?? null,
    end: node.end,
    endTagStart: node.endTagStart ?? null,
    closed: node.closed,
    attributes:
      node.attributes == null
        ? null
        : Object.entries(node.attributes).map(([name, value]) => ({
            name,
            value: value ?? null,
          })),
    children: node.children.map(nodeToJson),
  };
  return out;
}

const PARSER_CASES = [
  ['empty', ''],
  ['content_only', 'just text'],
  ['valid_nested', '<div><span>x</span></div>'],
  ['valid_void', '<div><br><img src="a.png"></div>'],
  ['void_with_end_tag', '<div><br>x</br></div>'],
  ['self_closing', '<div><span/></div>'],
  ['unclosed_element', '<div><span>x'],
  ['mismatched_tags', '<div><span>x</div></span>'],
  ['stray_end_tag', 'x</div><span>y</span>'],
  ['attribute_valueless', '<input disabled>'],
  ['attribute_quoted', '<div class="a b" id=\'x\'>y</div>'],
  ['duplicate_attributes', '<div class="a" class="b">y</div>'],
  ['script_content', '<script>if (a < b) {}</script>'],
  ['style_content', '<style>a { color: red; }</style>'],
  ['comment', '<div><!-- note --><span>x</span></div>'],
  ['doctype', '<!DOCTYPE html>\n<html><body>x</body></html>'],
  ['one_liner', '<div><b>a</b><i>b</i></div>'],
  ['crlf', '<div>\r\n  <span>x</span>\r\n</div>\r\n'],
  ['emoji', '<div title="😀">😀</div>'],
  ['uppercase', '<DIV ID="x" Class="a">y</DIV>'],
  ['no_start_tag_close', '<div <span>x</span>'],
  ['extra_close', '<div>x</div></div>'],
  ['nested_unclosed_parents', '<ul><li>a<li>b</ul>'],
];

function captureParser() {
  const result = [];
  for (const [name, text] of PARSER_CASES) {
    const document = createDocument(text);
    const htmlDocument = service.parseHTMLDocument(document);
    result.push({
      name,
      text,
      roots: htmlDocument.roots.map(nodeToJson),
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Document symbols.
// ---------------------------------------------------------------------------

function symbolToJson(symbol) {
  const out = {
    name: symbol.name,
    kind: symbol.kind,
    range: rangeFromLsp(symbol.range ?? symbol.location.range),
  };
  if (symbol.selectionRange) {
    out.selectionRange = rangeFromLsp(symbol.selectionRange);
  }
  if (symbol.containerName !== undefined) {
    out.containerName = symbol.containerName;
  }
  if (symbol.children) {
    out.children = symbol.children.map(symbolToJson);
  }
  return out;
}

const SYMBOL_CASES = [
  ['empty', ''],
  ['content_only', 'just text'],
  ['basic', '<div><span>x</span></div>'],
  ['id_class', '<div id="main" class="a b"><span class="c">x</span></div>'],
  ['id_with_quotes', '<div id=\'q\'>x</div>'],
  ['uppercase', '<DIV ID="x" CLASS="a">y</DIV>'],
  ['valueless_class', '<div class="">x</div>'],
  ['void_elements', '<div><br><img src="a"></div>'],
  ['one_liner', '<div><b>a</b><i>b</i></div>'],
  ['unclosed', '<div><span>x'],
  ['comment_doctype', '<!DOCTYPE html>\n<!-- c -->\n<div>x</div>'],
  ['crlf', '<div>\r\n  <span>x</span>\r\n</div>\r\n'],
  ['emoji', '<div title="😀">😀</div>'],
];

function captureSymbols() {
  const result = [];
  for (const [name, text] of SYMBOL_CASES) {
    const document = createDocument(text);
    const htmlDocument = service.parseHTMLDocument(document);
    result.push({
      name,
      text,
      hierarchical: service.findDocumentSymbols2(document, htmlDocument).map(symbolToJson),
      flat: service.findDocumentSymbols(document, htmlDocument).map(symbolToJson),
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Folding.
// ---------------------------------------------------------------------------

function foldingKindName(kind) {
  if (!kind) return null;
  if (kind === FoldingRangeKind.Comment) return 'comment';
  if (kind === FoldingRangeKind.Region) return 'region';
  if (kind === FoldingRangeKind.Imports) return 'imports';
  return String(kind);
}

const FOLDING_CASES = [
  ['basic', '<div>\n  <span>x</span>\n</div>\n', null],
  ['one_line', '<div><span>x</span></div>\n', null],
  ['nested', '<div>\n  <section>\n    <p>x</p>\n  </section>\n</div>\n', null],
  ['close_on_same_line', '<div>\n  <span>x</span></div>\n', null],
  ['comment', '<!-- one\ntwo -->\n<div>x</div>\n', null],
  ['comment_one_line', '<!-- one -->\n<div>x</div>\n', null],
  ['region', '<!-- #region A -->\n<div>x</div>\n<!-- #endregion -->\n', null],
  ['region_indented', '\n  <!-- #region A -->\n  <div>x</div>\n  <!-- #endregion -->\n', null],
  ['region_multiline', '<!-- #region A\ntext -->\n<div>x</div>\n<!-- #endregion\nmore -->\n', null],
  ['region_no_end', '<!-- #region A -->\n<div>x</div>\n', null],
  ['region_in_element', '<div>\n<!-- #region x -->\n<span>y</span>\n<!-- #endregion -->\n</div>\n', null],
  ['void_elements', '<div>\n  <br>\n  <img src="a">\n</div>\n', null],
  ['void_with_end_tag', '<div>\n  <br>x</br>\n</div>\n', null],
  ['script', '<script>\nvar x = 1;\n</script>\n', null],
  ['style', '<style>\n.a{color:red}\n</style>\n', null],
  ['empty', '', null],
  ['blank_lines', '\n\n', null],
  ['crlf', '<div>\r\n  <span>x</span>\r\n</div>\r\n', null],
  ['emoji', '<div title="😀">\n😀\n</div>\n', null],
  ['unclosed_element', '<div>\n  <span>x\n', null],
  ['nested_limit_2', '<div>\n  <section>\n    <p>x</p>\n  </section>\n</div>\n', 2],
  ['nested_limit_1', '<div>\n  <section>\n    <p>x</p>\n  </section>\n</div>\n', 1],
  ['many_limit_3', '<div>\n<a>x</a>\n<b>x</b>\n<c>x</c>\n<d>x</d>\n</div>\n', 3],
  ['nested4', '<a>\n<b>\n<c>\n<d>\nx\n</d>\n</c>\n</b>\n</a>\n', null],
  ['nested4_limit_2', '<a>\n<b>\n<c>\n<d>\nx\n</d>\n</c>\n</b>\n</a>\n', 2],
  ['siblings_limit_1', '<a>\nx\n</a>\n<b>\ny\n</b>\n<c>\nz\n</c>\n', 1],
  ['siblings', '<a>\nx\n</a>\n<b>\ny\n</b>\n<c>\nz\n</c>\n', null],
  ['sibling_mixed_nested', '<a>\n<b>\nx\n</b>\n<c>\ny\n</c>\n</a>\n', 2],
];

function captureFolding() {
  const result = [];
  for (const [name, text, rangeLimit] of FOLDING_CASES) {
    const document = createDocument(text);
    const ranges = service.getFoldingRanges(
      document,
      rangeLimit == null ? undefined : { rangeLimit }
    );
    result.push({
      name,
      text,
      rangeLimit: rangeLimit ?? null,
      ranges: ranges.map((r) => ({
        startLine: r.startLine + 1,
        endLine: r.endLine + 1,
        kind: foldingKindName(r.kind),
      })),
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Document links.
// ---------------------------------------------------------------------------

// `extensions/html-language-features/server/src/utils/documentContext.ts`
// (`getDocumentContext(documentUri, workspaceFolders)`); reproduced here so the
// reference records the real VS Code resolution, not a simplified one.
const hierarchicalSchemes = new Set(['http', 'https', 'file']);

function getDocumentContext(documentUri, workspaceFolders) {
  function getRootFolder() {
    for (const folder of workspaceFolders) {
      let folderURI = folder.uri;
      if (!folderURI.endsWith('/')) {
        folderURI = folderURI + '/';
      }
      if (documentUri.startsWith(folderURI)) {
        return folderURI;
      }
    }
    return undefined;
  }
  return {
    resolveReference: (ref, base = documentUri) => {
      if (ref.match(/^\w[\w\d+.-]*:/)) {
        return ref;
      }
      if (ref[0] === '/') {
        const folderUri = getRootFolder();
        if (folderUri) {
          return folderUri + ref.substring(1);
        }
      }
      const parsedBase = URI.parse(base);
      const baseUri = parsedBase.with({ scheme: parsedBase.scheme.toLowerCase() });
      if (!isHierarchicalBase(baseUri, documentUri)) {
        return undefined;
      }
      const baseUriDir = baseUri.path.endsWith('/') ? baseUri : Utils.dirname(baseUri);
      return Utils.resolvePath(baseUriDir, ref).toString(true);
    },
  };
}

function isHierarchicalBase(baseUri, documentUri) {
  return (
    hierarchicalSchemes.has(baseUri.scheme) ||
    baseUri.scheme === URI.parse(documentUri).scheme.toLowerCase()
  );
}

const LINK_DOCUMENT_URI = 'file:///project/index.html';
const LINK_WORKSPACE = [{ uri: 'file:///project' }];

const LINK_CASES = [
  ['href_relative', '<a href="other.html">x</a>'],
  ['href_single_quotes', "<a href='other.html'>x</a>"],
  ['href_unquoted', '<a href=other.html>x</a>'],
  ['src_relative', '<img src="images/a.png">'],
  ['src_slash_absolute', '<img src="/assets/a.png">'],
  ['href_absolute_http', '<a href="https://example.com/x">x</a>'],
  ['href_protocol_relative', '<a href="//example.com/x">x</a>'],
  ['href_parent', '<a href="../up.html">x</a>'],
  ['href_subdir', '<a href="sub/dir/x.css">x</a>'],
  ['href_fragment_only', '<div id="target"></div>\n<a href="#target">x</a>'],
  ['href_fragment_missing', '<a href="#missing">x</a>'],
  ['href_empty', '<a href="">x</a>'],
  ['href_space', '<a href=" ">x</a>'],
  ['href_javascript', '<a href="javascript:void(0)">x</a>'],
  ['href_with_newline', '<a href="a\nb.html">x</a>'],
  ['multiple_links', '<a href="a.html"><img src="b.png"></a>'],
  ['non_path_attribute', '<a title="x.html" href="a.html">x</a>'],
  ['wrong_tag_attribute', '<a src="a.html">x</a>'],
  ['img_href_not_path', '<img href="a.html">'],
  ['video_poster', '<video src="v.mp4" poster="p.png"></video>'],
  ['form_action', '<form action="send.php"></form>'],
  ['object_data', '<object data="a.bin"></object>'],
  ['base_tag', '<base href="sub/">\n<a href="a.html">x</a>'],
  ['base_tag_absolute', '<base href="https://example.com/dir/">\n<a href="a.html">x</a>'],
  ['link_tag_href', '<link rel="stylesheet" href="style.css">'],
  ['script_src', '<script src="app.js"></script>'],
  ['handlebars_language', '<a href="{{url}}">x</a>', 'handlebars'],
  ['crlf', '<a href="a.html">x</a>\r\n<img src="b.png">\r\n'],
  ['emoji', '<a href="😀.html">x</a>'],
  ['empty_document', ''],
  ['unclosed_tag', '<a href="a.html"'],
  ['href_query_fragment', '<a href="a.html?v=1#top">x</a>'],
  ['href_dot', '<a href="./a.html">x</a>'],
  ['base_then_subdir', '<base href="sub/">\n<a href="x/y.html">x</a>'],
  ['base_empty', '<base href="">\n<a href="a.html">x</a>'],
  ['two_bases', '<base href="one/">\n<base href="two/">\n<a href="a.html">x</a>'],
  ['body_background', '<body background="bg.png">'],
];

function captureLinks() {
  const result = [];
  for (const [name, text, languageId] of LINK_CASES) {
    const document = createDocument(text, LINK_DOCUMENT_URI, languageId ?? 'html');
    const context = getDocumentContext(LINK_DOCUMENT_URI, LINK_WORKSPACE);
    const withContext = service.findDocumentLinks(document, context);
    const withoutContext = service.findDocumentLinks(document, null);
    result.push({
      name,
      text,
      uri: LINK_DOCUMENT_URI,
      languageId: languageId ?? 'html',
      withContext: withContext.map((link) => ({
        range: rangeFromLsp(link.range),
        target: link.target ?? null,
      })),
      withoutContext: withoutContext.map((link) => ({
        range: rangeFromLsp(link.range),
        target: link.target ?? null,
      })),
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// v2: full language-facts data (tags / attributes / value sets / entities).
// ---------------------------------------------------------------------------

const htmlEntitiesModule = require(
  'vscode-html-languageservice/lib/umd/parser/htmlEntities.js'
);
const webCustomDataModule = require(
  'vscode-html-languageservice/lib/umd/languageFacts/data/webCustomData.js'
);

// FNV-1a (32 bit) over UTF-16 code units; the Dart tests reimplement this
// (same loop, `& 0xFFFFFFFF` equals JS `Math.imul` for 32-bit operands) to
// compare long markdown documentation without storing it twice in the
// reference.
function fnv1a32(value) {
  let hash = 0x811c9dc5;
  for (let i = 0; i < value.length; i++) {
    hash = (hash ^ value.charCodeAt(i)) >>> 0;
    hash = Math.imul(hash, 16777619) >>> 0;
  }
  return hash;
}

function documentationValue(description) {
  if (description == null) return null;
  return typeof description === 'string' ? description : description.value;
}

// Data descriptions are stored in full (they are the source of truth for the
// generated Dart data); completion/hover items store a hash/length instead so
// the reference does not repeat them.
function markupToJson(description, { withValue }) {
  const value = documentationValue(description);
  if (value == null) return null;
  const kind = typeof description === 'string' ? 'markdown' : description.kind;
  const json = { kind, length: value.length, hash: fnv1a32(value) };
  if (withValue) json.value = value;
  return json;
}

function referencesToJson(references) {
  return (references ?? []).map((reference) => ({
    name: reference.name,
    url: reference.url,
  }));
}

function attributeValueToJson(value, { withValue }) {
  const out = {
    name: value.name,
    description: markupToJson(value.description, { withValue }),
  };
  const references = referencesToJson(value.references);
  if (references.length) out.references = references;
  return out;
}

function attributeToJson(attribute, { withValue }) {
  const out = {
    name: attribute.name,
    description: markupToJson(attribute.description, { withValue }),
  };
  if (attribute.valueSet) out.valueSet = attribute.valueSet;
  if (attribute.values && attribute.values.length) {
    out.values = attribute.values.map((value) =>
      attributeValueToJson(value, { withValue })
    );
  }
  const references = referencesToJson(attribute.references);
  if (references.length) out.references = references;
  return out;
}

function tagToJson(tag, { withValue }) {
  const out = {
    name: tag.name,
    void: tag.void === true,
    description: markupToJson(tag.description, { withValue }),
    attributes: (tag.attributes ?? []).map((attribute) =>
      attributeToJson(attribute, { withValue })
    ),
  };
  const references = referencesToJson(tag.references);
  if (references.length) out.references = references;
  return out;
}

function captureDataV2() {
  const provider = ls.getDefaultHTMLDataProvider();
  const tags = provider
    .provideTags()
    .map((tag) => tagToJson(tag, { withValue: true }));
  const globalAttributes = (
    webCustomDataModule.htmlData.globalAttributes ?? []
  ).map((attribute) => attributeToJson(attribute, { withValue: true }));
  const valueSets = (webCustomDataModule.htmlData.valueSets ?? []).map(
    (valueSet) => ({
      name: valueSet.name,
      values: valueSet.values.map((value) =>
        attributeValueToJson(value, { withValue: true })
      ),
    })
  );
  // `HTMLCompletion.collectCharacterEntityProposals` iterates
  // `htmlEntities.entities` with `for (const entity in entities)`, i.e. the
  // object key order (insertion order of the upstream module). Capturing that
  // order is what pins the completion item order.
  const entities = [];
  for (const name of Object.keys(htmlEntitiesModule.entities)) {
    entities.push({ name, char: htmlEntitiesModule.entities[name] });
  }
  return { tags, globalAttributes, valueSets, entities };
}

// ---------------------------------------------------------------------------
// Completion (`doComplete`, the entry the Monaco HTML worker calls).
// ---------------------------------------------------------------------------

// Cursor cases use a `|` marker like the other captures: the marker is
// stripped from the stored text and its offset becomes the 1-based position.
function splitCursorCase(markedText) {
  const offset = markedText.indexOf('|');
  if (offset < 0) throw new Error(`missing cursor marker in ${markedText}`);
  const text = markedText.slice(0, offset) + markedText.slice(offset + 1);
  const document = createDocument(text);
  const position = document.positionAt(offset);
  return {
    text,
    position: [position.line + 1, position.character + 1],
    offset,
  };
}

// The option set the Monaco HTML worker / VS Code server pass to
// `doComplete`: `{ hideAutoCompleteProposals, attributeDefaultValue }` plus
// per-provider enable/disable flags (`settings[providerId] !== false`).
function completionSettings(options) {
  if (!options) return undefined;
  const settings = {};
  if (options.hideAutoCompleteProposals) settings.hideAutoCompleteProposals = true;
  if (options.attributeDefaultValue) {
    settings.attributeDefaultValue = options.attributeDefaultValue;
  }
  for (const providerId of options.disabledProviders ?? []) {
    settings[providerId] = false;
  }
  return settings;
}

function textEditToJson(textEdit) {
  if (!textEdit) return null;
  return { range: rangeFromLsp(textEdit.range), newText: textEdit.newText };
}

function completionDocumentationToJson(documentation) {
  if (documentation == null) return null;
  if (typeof documentation === 'string') {
    return {
      type: 'string',
      length: documentation.length,
      hash: fnv1a32(documentation),
    };
  }
  return {
    type: 'markup',
    kind: documentation.kind,
    length: documentation.value.length,
    hash: fnv1a32(documentation.value),
  };
}

function completionItemToJson(item) {
  const out = {
    label: item.label,
    kind: item.kind,
    insertTextFormat: item.insertTextFormat ?? null,
    textEdit: textEditToJson(item.textEdit),
    documentation: completionDocumentationToJson(item.documentation),
  };
  if (item.filterText !== undefined && item.filterText !== null) {
    out.filterText = item.filterText;
  }
  // Upstream's HTML completion never sets `sortText`; capture the field anyway
  // so the absence is asserted (null) instead of assumed.
  out.sortText = item.sortText ?? null;
  if (item.command) {
    out.command = {
      title: item.command.title,
      command: item.command.command,
    };
  }
  return out;
}

// `HTMLCompletion.collectCharacterEntityProposals` emits one item per entity
// (2125 of them). They all share kind/insertTextFormat/range and their
// documentation is `Character entity representing '<char>'`; the compact
// form records that template once plus a few samples, and the Dart test
// rebuilds the full expected list from `data.entities` (captured order) plus
// `data.entities[name].char`.
function compactEntityItems(entityItems) {
  const first = entityItems[0];
  const label = first.label;
  if (!label.startsWith('&') || !label.endsWith(';')) {
    throw new Error(`unexpected entity completion label ${label}`);
  }
  const documentationTemplate = "Character entity representing '{char}'";
  for (const item of entityItems) {
    if (typeof item.documentation !== 'string') {
      throw new Error('entity completion documentation is not a string');
    }
  }
  const samples = entityItems
    .slice(0, 3)
    .concat(entityItems.slice(-2))
    .map((item) => ({
      label: item.label,
      documentation: item.documentation,
    }));
  return {
    count: entityItems.length,
    kind: first.kind,
    insertTextFormat: first.insertTextFormat ?? null,
    textEditRange: rangeFromLsp(first.textEdit.range),
    labelTemplate: '&{name}',
    newTextTemplate: '&{name}',
    documentationTemplate,
    samples,
  };
}

function isEntityCompletionItem(item) {
  return (
    typeof item.documentation === 'string' &&
    item.documentation.startsWith('Character entity representing ')
  );
}

const COMPLETION_CASES = [
  {
    name: 'tag_open_empty',
    marked: '<|',
  },
  {
    name: 'tag_open_partial',
    marked: '<div|',
  },
  {
    name: 'tag_open_uppercase',
    marked: '<DIV|',
  },
  {
    name: 'tag_open_with_space',
    marked: '<div |',
  },
  {
    name: 'tag_open_partial_attr',
    marked: '<div c|',
  },
  {
    name: 'tag_open_second_attr',
    marked: '<div class="a" |',
  },
  {
    name: 'tag_open_unknown_tag',
    marked: '<foo |',
  },
  {
    name: 'tag_open_data_dash',
    marked: '<div data-|',
  },
  {
    name: 'tag_open_existing_data_attr',
    marked: '<div data-foo="1" data-|',
  },
  {
    name: 'tag_open_style_attr',
    marked: '<div sty|',
  },
  {
    name: 'tag_open_single_quotes',
    marked: '<div |',
    options: { attributeDefaultValue: 'singlequotes' },
  },
  {
    name: 'tag_open_empty_value',
    marked: '<div |',
    options: { attributeDefaultValue: 'empty' },
  },
  {
    name: 'tag_open_disabled_provider',
    marked: '<div |',
    options: { disabledProviders: ['html5'] },
  },
  {
    name: 'auto_close_tag',
    marked: '<div>|',
  },
  {
    name: 'auto_close_void',
    marked: '<br>|',
  },
  {
    name: 'auto_close_hidden',
    marked: '<div>|',
    options: { hideAutoCompleteProposals: true },
  },
  {
    name: 'close_tag_open',
    marked: '</|',
  },
  {
    name: 'close_tag_partial',
    marked: '</di|',
  },
  {
    name: 'close_tag_after_start',
    marked: '<div></|',
  },
  {
    name: 'close_tag_unclosed',
    marked: '<div><span></|',
  },
  {
    name: 'close_tag_indented',
    marked: '<div>\n  <span>\n    </span|',
  },
  {
    name: 'attr_value_quoted_partial',
    marked: '<input type="t|',
  },
  {
    name: 'attr_value_quoted_empty',
    marked: '<input type="|',
  },
  {
    name: 'attr_value_single_quoted',
    marked: "<input type='t|",
  },
  {
    name: 'attr_value_unquoted',
    marked: '<input type=te|',
  },
  {
    name: 'attr_value_after_equals',
    marked: '<input type=|',
  },
  {
    name: 'attr_value_no_values',
    marked: '<div class="|',
  },
  {
    name: 'attr_value_target',
    marked: '<a target="|',
  },
  {
    name: 'entity_content_partial',
    marked: '<div>&am|',
    compactEntities: true,
  },
  {
    name: 'entity_content_full',
    marked: '<div>&|',
    compactEntities: true,
  },
  {
    name: 'entity_in_attr_value',
    marked: '<div title="&am|',
    compactEntities: true,
  },
  {
    name: 'entity_none_content',
    marked: '<div>x|',
  },
  {
    name: 'empty_document',
    marked: '|',
  },
  {
    name: 'tag_open_line0_partial',
    marked: '<h|',
  },
];

function captureCompletion() {
  const result = [];
  for (const completionCase of COMPLETION_CASES) {
    const { text, position } = splitCursorCase(completionCase.marked);
    const document = createDocument(text);
    const htmlDocument = service.parseHTMLDocument(document);
    const list = service.doComplete(
      document,
      { line: position[0] - 1, character: position[1] - 1 },
      htmlDocument,
      completionSettings(completionCase.options)
    );
    const entityItems = list.items.filter(isEntityCompletionItem);
    const plainItems = list.items.filter((item) => !isEntityCompletionItem(item));
    const entry = {
      name: completionCase.name,
      text,
      position,
      options: completionCase.options ?? {},
      result: {
        isIncomplete: list.isIncomplete,
        items: plainItems.map(completionItemToJson),
      },
    };
    if (entityItems.length && completionCase.compactEntities) {
      // Entity proposals are appended after every provider item, so the
      // compact group keeps its position (list end) implicitly.
      entry.result.entityItems = compactEntityItems(entityItems);
    } else if (entityItems.length) {
      entry.result.items = list.items.map(completionItemToJson);
    }
    result.push(entry);
  }
  return result;
}

// ---------------------------------------------------------------------------
// Hover (`doHover`).
// ---------------------------------------------------------------------------

function hoverContentsToJson(contents) {
  if (contents == null) return null;
  if (typeof contents === 'string') return { type: 'string', value: contents };
  if (Array.isArray(contents)) {
    return {
      type: 'markedStrings',
      items: contents.map((part) =>
        typeof part === 'string'
          ? { type: 'string', value: part }
          : {
              type: 'markup',
              kind: part.kind ?? null,
              value: part.value,
              language: part.language ?? null,
            }
      ),
    };
  }
  return { type: 'markup', kind: contents.kind, value: contents.value };
}

function hoverToJson(hover) {
  if (!hover) return null;
  return {
    contents: hoverContentsToJson(hover.contents),
    range: hover.range ? rangeFromLsp(hover.range) : null,
  };
}

const HOVER_CASES = [
  { name: 'tag_start_name', marked: '<di|v></div>' },
  { name: 'tag_start_boundary', marked: '<div|></div>' },
  { name: 'tag_start_void', marked: '<b|r>' },
  { name: 'tag_end_name', marked: '<div></di|v>' },
  { name: 'tag_uppercase', marked: '<DIV|></DIV>' },
  { name: 'tag_unknown', marked: '<foo|></foo>' },
  { name: 'tag_unclosed', marked: '<div|' },
  { name: 'attr_name', marked: '<div cla|ss="a"></div>' },
  { name: 'attr_name_valueless', marked: '<div dis|abled></div>' },
  { name: 'attr_name_unknown', marked: '<div fo|o="x"></div>' },
  { name: 'attr_value_known', marked: '<img loading="|lazy">' },
  { name: 'attr_value_no_description', marked: '<div class="|a"></div>' },
  { name: 'entity_content', marked: '<div>&|amp;</div>' },
  { name: 'entity_content_end', marked: '<div>&am|p;</div>' },
  { name: 'entity_attr_value', marked: '<div title="&am|p;"></div>' },
  { name: 'content_text', marked: '<div>|x</div>' },
  { name: 'empty_document', marked: '|' },
  {
    name: 'tag_documentation_disabled',
    marked: '<di|v></div>',
    options: { documentation: false },
  },
  {
    name: 'tag_references_disabled',
    marked: '<di|v></div>',
    options: { references: false },
  },
  {
    name: 'tag_documentation_and_references_disabled',
    marked: '<di|v></div>',
    options: { documentation: false, references: false },
  },
  {
    name: 'attr_documentation_disabled',
    marked: '<div cla|ss="a"></div>',
    options: { documentation: false },
  },
];

function captureHover() {
  const result = [];
  for (const hoverCase of HOVER_CASES) {
    const { text, position } = splitCursorCase(hoverCase.marked);
    const document = createDocument(text);
    const htmlDocument = service.parseHTMLDocument(document);
    const hover = service.doHover(
      document,
      { line: position[0] - 1, character: position[1] - 1 },
      htmlDocument,
      hoverCase.options
    );
    result.push({
      name: hoverCase.name,
      text,
      position,
      options: hoverCase.options ?? {},
      hover: hoverToJson(hover),
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Formatting (`format`, the entry the Monaco HTML worker calls).
// ---------------------------------------------------------------------------

// `category` marks the expected relationship of this port's formatter to
// upstream:
//  * "parity": the conservative formatter reproduces upstream output exactly
//    (asserted against this capture);
//  * "deviation": upstream rewrites line structure / normalizes self-closing
//    tags / formats embedded CSS-JS (see meta.notes); this port only re-indents
//    existing lines, and the tests assert the whitespace-only contract instead.
const FORMATTING_CASES = [
  { name: 'empty_document', text: '', options: { tabSize: 2, insertSpaces: true } },
  { name: 'text_only', text: 'hello', options: { tabSize: 2, insertSpaces: true } },
  {
    name: 'nested_indent',
    text: '<div>\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'nested_two_levels',
    text: '<div>\n<div>\n<span>x</span>\n</div>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'already_indented',
    text: '<div>\n  <span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'strip_wrong_indent',
    text: '<div>\n      <span>x</span>\n   </div>\n',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'inline_one_line',
    text: '<div><span>x</span></div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'block_same_line_text',
    text: '<div>hello</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'text_line',
    text: '<div>\nhello\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'comments',
    text: '<div>\n<!-- note -->\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'void_elements',
    text: '<div>\n<br>\n<img src="a.png">\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'script_content',
    text: '<script>\nvar x = 1;\n</script>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'pre_content',
    text: '<div>\n<pre>a\nb</pre>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'blank_lines',
    text: '<div>\n\n\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'trailing_whitespace',
    text: '<div>   \n<span>x</span>  \n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'unclosed',
    text: '<div>\n<span>x',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'uppercase',
    text: '<DIV>\n<SPAN>x</SPAN>\n</DIV>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'deep_nesting',
    text: '<a>\n<b>\n<c>\n<d>\nx\n</d>\n</c>\n</b>\n</a>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'mixed_text',
    text: '<div>\nhello\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'span_multiline',
    text: '<div>\n<span>\ntext\n</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'list_items',
    text: '<ul>\n<li>a</li>\n<li>b</li>\n</ul>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'nested_indent_tab_size_4',
    text: '<div>\n<span>x</span>\n</div>',
    options: { tabSize: 4, insertSpaces: true },
  },
  {
    name: 'nested_indent_tabs',
    text: '<div>\n<span>x</span>\n</div>',
    options: { tabSize: 4, insertSpaces: false },
  },
  {
    name: 'nested_indent_tab_size_4_on_already_indented',
    text: '<div>\n    <span>x</span>\n</div>',
    options: { tabSize: 4, insertSpaces: true },
  },
  {
    name: 'attrs_single_line',
    text: '<div class="a" id="b">x</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'range_span',
    text: '<div>\n<span>x</span>\n<span>y</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
    range: [2, 1, 4, 1],
  },
  {
    name: 'range_text_line',
    text: '<div>\n   hello\n</div>',
    options: { tabSize: 2, insertSpaces: true },
    range: [2, 4, 2, 9],
  },
  {
    name: 'range_inside_start_tag_unchanged',
    text: '<div class="a">x</div>',
    options: { tabSize: 2, insertSpaces: true },
    range: [1, 6, 1, 15],
  },
  {
    name: 'range_tab_size_4',
    text: '<div>\n<span>x</span>\n<span>y</span>\n</div>',
    options: { tabSize: 4, insertSpaces: true },
    range: [2, 1, 4, 1],
  },
  {
    name: 'single_line_range',
    text: '<div>\n  <span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
    range: [2, 1, 3, 1],
  },
  {
    name: 'whole_line_range_unindented',
    text: '<div>\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
    range: [2, 1, 3, 1],
  },
  {
    name: 'end_with_newline',
    text: '<div>\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true, endWithNewline: true },
  },
  {
    name: 'end_with_newline_trailing',
    text: '<div>\n<span>x</span>\n</div>\n',
    options: { tabSize: 2, insertSpaces: true, endWithNewline: true },
  },
  {
    name: 'indent_empty_lines',
    text: '<div>\n\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true, indentEmptyLines: true },
  },
  {
    name: 'empty_range',
    text: '<div>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
    range: [2, 1, 2, 1],
  },
  // Deviations: upstream repaints line structure.
  {
    name: 'one_line_blocks',
    text: '<div><div><span>x</span></div></div>',
    options: { tabSize: 2, insertSpaces: true },
    category: 'deviation',
  },
  {
    name: 'siblings_one_line',
    text: '<p>a</p><p>b</p>',
    options: { tabSize: 2, insertSpaces: true },
    category: 'deviation',
  },
  {
    name: 'self_closing',
    text: '<div>\n<br/>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
    category: 'deviation',
  },
  {
    name: 'crlf',
    text: '<div>\r\n<span>x</span>\r\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'style_content',
    text: '<style>\na { color: red; }\n</style>',
    options: { tabSize: 2, insertSpaces: true },
    category: 'deviation',
  },
  {
    name: 'doctype_extra_liners',
    text: '<!DOCTYPE html>\n<html>\n<body>\nx\n</body>\n</html>',
    options: { tabSize: 2, insertSpaces: true },
    category: 'deviation',
  },
  {
    name: 'preserve_newlines_false',
    text: '<div>\n\n\n<span>x</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true, preserveNewLines: false },
    category: 'deviation',
  },
  {
    name: 'wrap_line_length',
    text:
      '<div><p>' + 'word '.repeat(30) + '</p></div>',
    options: { tabSize: 2, insertSpaces: true, wrapLineLength: 40 },
    category: 'deviation',
  },
  {
    name: 'unformatted_tag',
    text: '<div>\n<span>\nx\n</span>\n</div>',
    options: { tabSize: 2, insertSpaces: true, unformatted: 'span' },
  },
  {
    name: 'content_unformatted_textarea',
    text: '<div>\n<textarea>\na\n  b\n</textarea>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'pre_indented_close',
    text: '<div>\n  <pre>\na\n  </pre>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
  {
    name: 'pre_inline_close',
    text: '<div>\n<pre>a\n   b\n</pre>\n</div>',
    options: { tabSize: 2, insertSpaces: true },
  },
];

function rangeFromJson(range) {
  if (!range) return undefined;
  return {
    start: { line: range[0] - 1, character: range[1] - 1 },
    end: { line: range[2] - 1, character: range[3] - 1 },
  };
}

function captureFormatting() {
  const result = [];
  for (const formattingCase of FORMATTING_CASES) {
    const document = createDocument(formattingCase.text);
    const edits = service.format(
      document,
      rangeFromJson(formattingCase.range),
      formattingCase.options
    );
    result.push({
      name: formattingCase.name,
      text: formattingCase.text,
      options: formattingCase.options,
      range: formattingCase.range ?? null,
      category: formattingCase.category ?? 'parity',
      edits: edits.map((edit) => ({
        range: rangeFromLsp(edit.range),
        newText: edit.newText,
      })),
    });
  }
  return result;
}

// ---------------------------------------------------------------------------
// Misc: `document.positionAt` / `offsetAt` reference pairs used by helpers.
// ---------------------------------------------------------------------------

const OFFSET_CASES = [
  ['simple', 'abcdef'],
  ['two_lines', 'ab\ncd'],
  ['crlf', 'ab\r\ncd'],
  ['trailing_eol', 'ab\n'],
  ['empty', ''],
  ['emoji', 'a😀b'],
];

function captureOffsets() {
  const result = [];
  for (const [name, text] of OFFSET_CASES) {
    const document = createDocument(text);
    const positions = [];
    for (let offset = 0; offset <= text.length; offset++) {
      positions.push({
        offset,
        position: positionFromLsp(document.positionAt(offset)),
      });
    }
    result.push({ name, text, lineCount: document.lineCount, positions });
  }
  return result;
}

const reference = {
  meta: {
    // v2 appends completion/hover/formatting plus the full language-facts data
    // (tags/attributes/value sets/entities). Every v1 section is unchanged.
    schema: 'monaco-html-language-reference/v2',
    capturedWith:
      `vscode-html-languageservice@${htmlServicePkg.version} (from monaco-editor ${checkoutPkg.version} node_modules)`,
    monacoCheckout:
      'MONACO_CHECKOUT env var, or ~/Documents/Code/Html/monaco-editor (local default)',
    monacoCommit: '85549d05',
    htmlLanguageServiceVersion: htmlServicePkg.version,
    coordinates:
      '1-based lines and columns; ranges are [startLine, startColumn, endLine, endColumn]',
    captureScript: 'test/monaco/languages/html/tools/capture_upstream.mjs',
    notes: [
      'The language service is created like the Monaco HTML worker: getLanguageService({ useDefaultDataProvider: true }).',
      'Scanner token streams come from createScanner(text, 0, WithinContent, emitPseudoCloseTags); the second variant of each case uses emitPseudoCloseTags=true (the parser mode).',
      'Offsets are 0-based UTF-16 offsets; lengths are getTokenLength() values; errors are getTokenError() strings (untranslated @vscode/l10n messages here).',
      'The parser tree records tag/start/startTagEnd/end/endTagStart/closed/attributes in upstream Node semantics (attributes are last-write-wins name/value pairs, valueless attributes are null).',
      'Symbol kinds are LSP SymbolKind numbers (8 = Field); names are nodeToName output (tag + #id + .class list). Ranges are Node ranges; selectionRange equals range in findDocumentSymbols2.',
      'Flat symbols come from findDocumentSymbols (depth-first walk of the hierarchical tree, containerName = parent symbol name or "" at the root).',
      'Folding range lines are 1-based inclusive; kinds are comment/region or null; rangeLimit is applied like HTMLFolding.limitRanges.',
      'Links are captured twice: with the VS Code server getDocumentContext resolution (file:///project/index.html in workspace file:///project) and with documentContext=null (the Monaco HTML worker passes null).',
      'Upstream HTML has no validation API: vscode-html-languageservice exports no doValidation and VS Code htmlMode.ts implements no doValidation. Dart validation is a documented extension.',
      'v2 data: tags/globalAttributes/valueSets are the default @vscode/web-custom-data provider contents (lib/umd/languageFacts/data/webCustomData.js); descriptions are stored in full (normalized to {kind,value}); entities are htmlEntities.entities in the module object-key order (that order is what shapes completion proposals).',
      'Completion cases use a "|" cursor marker; positions are 1-based. They call doComplete (the entry Monaco htmlWorker.ts uses, i.e. without a fileSystemProvider, so no path completion and no completion participants).',
      'Completion item documentation is stored as {type:"markup"|"string", length, hash} (FNV-1a/32 over UTF-16 code units) because the full markdown lives in the data section; hover contents store the full string. Upstream never sets sortText on HTML completion items, so every item records sortText: null.',
      'Entity proposal items (2125 of them, appended after the provider items) are compacted: count/kind/insertTextFormat/textEditRange plus the documentation template and five doc samples. The full expected list is recovered from data.entities (order) plus its char.',
      'Hover contents are MarkupContent(kind:"markdown") for tag/attribute/value documentation and a plain string for entity hovers (upstream does not wrap entity text when the client supports markdown).',
      'Formatting cases record the upstream edits of vscode-html-languageservice.format (no embedded CSS/JS formatting: the Monaco htmlWorker.format call is a plain language-service format). category "parity" marks cases this port reproduces exactly; category "deviation" marks cases where js-beautify rewrites line structure or normalizes tokens (see the formatter file header).',
      'Not captured: highlights, rename, selection ranges, linked editing, findMatchingTagPosition, doTagComplete/doQuoteComplete (VS Code-only entries; the Monaco worker exposes no such methods), document colors (upstream HTML has none).',
    ],
  },
  data: { ...captureData(), ...captureDataV2() },
  offsets: captureOffsets(),
  scanner: captureScanner(),
  parser: captureParser(),
  symbols: captureSymbols(),
  folding: captureFolding(),
  links: captureLinks(),
  completion: captureCompletion(),
  hover: captureHover(),
  formatting: captureFormatting(),
};

fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
const counts = {
  scanner: reference.scanner.length,
  parser: reference.parser.length,
  symbols: reference.symbols.length,
  folding: reference.folding.length,
  links: reference.links.length,
  offsets: reference.offsets.length,
  completion: reference.completion.length,
  hover: reference.hover.length,
  formatting: reference.formatting.length,
  voidElements: reference.data.voidElements.length,
  tags: reference.data.tags.length,
  globalAttributes: reference.data.globalAttributes.length,
  valueSets: reference.data.valueSets.length,
  entities: reference.data.entities.length,
};
console.log(`wrote ${outFile}`, counts);
