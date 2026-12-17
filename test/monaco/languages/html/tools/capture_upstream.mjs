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
    schema: 'monaco-html-language-reference/v1',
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
      'Completion, hover, highlights, rename, selection ranges, formatting (js-beautify) and color providers are not part of this capture.',
    ],
  },
  data: captureData(),
  offsets: captureOffsets(),
  scanner: captureScanner(),
  parser: captureParser(),
  symbols: captureSymbols(),
  folding: captureFolding(),
  links: captureLinks(),
};

fs.writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
const counts = {
  scanner: reference.scanner.length,
  parser: reference.parser.length,
  symbols: reference.symbols.length,
  folding: reference.folding.length,
  links: reference.links.length,
  offsets: reference.offsets.length,
  voidElements: reference.data.voidElements.length,
};
console.log(`wrote ${outFile}`, counts);
