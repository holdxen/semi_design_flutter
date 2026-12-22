#!/usr/bin/env node
// Captures the upstream document-link oracle for CSS / SCSS / LESS (wave144).
//
// Upstream: Monaco 0.57.0 drives `vscode-css-languageservice@6.2.14` from the
// Monaco checkout's `node_modules`. The link surface is
// `services/cssNavigation.js` (`findDocumentLinks`, `findDocumentLinks2`,
// `findUnresolvedLinks`, `resolveReference`, `resolveModuleReference`,
// `resolvePathToModule`, `fileExists`, `getModuleNameFromPath`),
// `services/scssNavigation.js` (`SCSSNavigation`, `toPathVariations`, the
// `sass:` short-circuit) and `utils/resources.js` (`dirname` / `joinPath` over
// `vscode-uri@3.0.8`). `findDocumentLinks` resolves references purely through
// the caller's `DocumentContext`; `findDocumentLinks2` additionally resolves
// `~...` / bare module specifiers / SCSS path variations / `importAliases`
// when a `fileSystemProvider` is configured (`getCSSLanguageService` passes
// `resolveModuleReferences = false`; `getLESSLanguageService` and
// `getSCSSLanguageService` pass `true`; only `SCSSNavigation` overrides
// `mapReference` with `toPathVariations` and drops `sass:` targets).
//
// The `DocumentContext` used here is a literal JS port of VS Code's
// `extensions/css-language-features/server/src/utils/documentContext.ts`
// (`getDocumentContext(documentUri, workspaceFolders)`) that the CSS language
// server passes to `findDocumentLinks2`.
//
// The in-memory file system only implements `stat(uri)`: listed `files` stat
// as `{ type: 1, size: 10 }`, listed `throws` throw, everything else returns
// `{ type: 0, size: -1 }` (upstream `fileExists` returns false for both the
// throw and the Unknown/-1 stat result). Every stat call is recorded, so the
// reference pins the exact probe order (`statCalls`) including SCSS
// `toPathVariations` and module lookups.
//
// `pathVariationCases` evaluate a verbatim copy of upstream's module-local
// `toPathVariations` (scssNavigation.js) for direct variation expectations.
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_css_document_links.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_css_document_links.mjs
//
// All coordinates are 1-based (upstream LSP ranges are 0-based and shifted
// +1). Dart never runs Node; every expectation here is committed test data.

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const ls = require('vscode-css-languageservice');
const { TextDocument } = ls;
const { URI, Utils } = require('vscode-uri');
const cssServicePkg = require('vscode-css-languageservice/package.json');
const checkoutPkg = require(path.join(checkout, 'package.json'));

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_css_document_links_reference.json'
);

const DEFAULT_URI = {
  css: 'file:///project/styles/main.css',
  scss: 'file:///project/styles/main.scss',
  less: 'file:///project/styles/main.less',
};

// Literal port of VS Code's getDocumentContext
// (extensions/css-language-features/server/src/utils/documentContext.ts).
function getDocumentContext(documentUri, workspaceFolders) {
  function getRootFolder() {
    for (const folder of workspaceFolders) {
      let folderURI = folder;
      if (!folderURI.endsWith('/')) folderURI = folderURI + '/';
      if (documentUri.startsWith(folderURI)) return folderURI;
    }
    return undefined;
  }
  return {
    resolveReference: (ref, base = documentUri) => {
      if (ref[0] === '/') {
        const folderUri = getRootFolder();
        if (folderUri) return folderUri + ref.substring(1);
      }
      const baseUri = URI.parse(base);
      const baseUriDir = baseUri.path.endsWith('/')
        ? baseUri
        : Utils.dirname(baseUri);
      return Utils.resolvePath(baseUriDir, ref).toString(true);
    },
  };
}

function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}

function linkToJson(link) {
  return {
    range: rangeFromLsp(link.range),
    target: link.target === undefined ? null : link.target,
  };
}

function createService(language, options) {
  const opts = { useDefaultDataProvider: true, ...(options || {}) };
  if (language === 'scss') return ls.getSCSSLanguageService(opts);
  if (language === 'less') return ls.getLESSLanguageService(opts);
  return ls.getCSSLanguageService(opts);
}

function makeFs(spec) {
  const files = new Set((spec && spec.files) || []);
  const throws = new Set((spec && spec.throws) || []);
  const statCalls = [];
  return {
    statCalls,
    provider: {
      stat: async (uri) => {
        statCalls.push(uri);
        if (throws.has(uri)) throw new Error('ENOENT');
        if (files.has(uri)) return { type: 1, ctime: 0, mtime: 0, size: 10 };
        return { type: 0, ctime: 0, mtime: 0, size: -1 };
      },
    },
  };
}

// Verbatim copy of the module-local `toPathVariations` in
// vscode-css-languageservice@6.2.14/lib/umd/services/scssNavigation.js.
function toPathVariations(target) {
  if (target.endsWith('.css')) {
    return [target];
  }
  if (target.endsWith('/')) {
    return [target + 'index.scss', target + '_index.scss'];
  }
  const targetUri = URI.parse(target.replace(/\.scss$/, ''));
  const basename = Utils.basename(targetUri);
  const dirname = Utils.dirname(targetUri);
  if (basename.startsWith('_')) {
    return [Utils.joinPath(dirname, basename + '.scss').toString(true)];
  }
  return [
    Utils.joinPath(dirname, basename + '.scss').toString(true),
    Utils.joinPath(dirname, '_' + basename + '.scss').toString(true),
    target + '/index.scss',
    target + '/_index.scss',
    Utils.joinPath(dirname, basename + '.css').toString(true),
  ];
}

// ---------------------------------------------------------------------------
// Sync fixtures: findDocumentLinks(document, stylesheet, documentContext).
// `documentUri` defaults to DEFAULT_URI[language]; `workspaceFolders`
// defaults to ['file:///project'].
// ---------------------------------------------------------------------------
const SYNC_CASES = [
  {
    name: 'css_imports_and_urls',
    language: 'css',
    text:
      '@import "theme.css";\n' +
      '@import url("base.css");\n' +
      '@import url(unquoted.css);\n' +
      "@import url( 'spaced.css' ) screen and (min-width: 100px);\n" +
      "@import url('single.css');\n" +
      'body { background-image: url("images/bg.png"); }\n',
  },
  {
    name: 'css_url_variants',
    language: 'css',
    text:
      '@font-face { src: url("font.woff2") format("woff2"); }\n' +
      '.a { background: url(img/logo.svg) no-repeat; }\n' +
      '.b { background: url(../shared/bg.png); }\n' +
      '.c { background: url(/assets/root.png); }\n' +
      '.d { background: url("./local.png"); }\n' +
      '.e { background: url(""); }\n' +
      '.f { background: url(); }\n' +
      '.g { background: url(data:image/png;base64,AAAA); }\n' +
      '.h { background: url(https://cdn.example.com/x.png); }\n' +
      '.i { background: url(http://example.com/a.png); }\n' +
      '.j { background: url(//example.com/proto.png); }\n',
  },
  {
    name: 'css_quirky_values',
    language: 'css',
    text:
      '.a { background: url(my image.png); }\n' +
      '.b { background: url(a.css?v=1#top); }\n' +
      '.c { background: url("a b.css"); }\n' +
      '.d { background: url(a%20b.css); }\n' +
      '.e { background: url("é.png"); }\n' +
      '.f { background: url("A/B/C.PNG"); }\n',
  },
  {
    name: 'css_nested_atrules',
    language: 'css',
    text:
      '@media (min-width: 10px) { .a { background: url(inside-media.png); } }\n' +
      '@supports (display: grid) { .b { background: url(inside-supports.png); } }\n' +
      '@keyframes k { from { background: url(keyframe.png); } }\n' +
      '@import "nested.css";\n',
  },
  {
    name: 'css_multiline_link',
    language: 'css',
    text:
      '@import\n' +
      '  "multiline.css";\n' +
      '.a {\n' +
      '  background:\n' +
      '    url(\n' +
      '      "multiline-url.png"\n' +
      '    );\n' +
      '}\n',
  },
  {
    name: 'css_data_and_schemes',
    language: 'css',
    text:
      '@import url(data:text/css;base64,AAAA);\n' +
      '@import "data:foo.css";\n' +
      '.a { background: url(data:image/png;base64,AAAA); }\n' +
      '@namespace url(http://www.w3.org/1999/xhtml);\n' +
      '@import "https://cdn.example.com/a.css";\n' +
      '@import "//cdn.example.com/b.css";\n' +
      '@import "mailto:foo@bar.com";\n' +
      '.b { background: url(ftp://example.com/x.png); }\n',
  },
  {
    name: 'css_crlf',
    language: 'css',
    text:
      '@import "a.css";\r\n' +
      '.x {\r\n' +
      '  background: url("b.png");\r\n' +
      '}\r\n',
  },
  {
    name: 'css_no_workspace_folder',
    language: 'css',
    documentUri: 'file:///other/main.css',
    workspaceFolders: ['file:///project'],
    text: '@import "theme.css";\n@import "/root.css";\n',
  },
  {
    name: 'css_empty_workspace_folders',
    language: 'css',
    workspaceFolders: [],
    text: '@import "theme.css";\n@import "/root.css";\n',
  },
  {
    name: 'css_untitled_document',
    language: 'css',
    documentUri: 'untitled:untitled-1',
    workspaceFolders: ['file:///project'],
    text: '@import url("base.css");\n@import "sub/theme.css";\n@import "/abs.css";\n',
  },
  {
    name: 'css_http_document',
    language: 'css',
    documentUri: 'https://example.com/assets/css/main.css?ver=2',
    workspaceFolders: [],
    text: '@import "theme.css";\n@import "../shared/base.css";\n@import "/root.css";\n.x { background: url("img/a.png"); }\n',
  },
  {
    name: 'css_http_document_with_port',
    language: 'css',
    documentUri: 'http://localhost:8080/assets/main.css',
    workspaceFolders: [],
    text: '@import "theme.css";\n',
  },
  {
    name: 'css_file_trailing_slash_base',
    language: 'css',
    documentUri: 'file:///project/styles/',
    workspaceFolders: ['file:///project'],
    text: '@import "theme.css";\n',
  },
  {
    name: 'scss_use_forward_sync',
    language: 'scss',
    text:
      '@use "theme";\n' +
      '@use "sass:math";\n' +
      '@forward "src/list";\n' +
      '@forward "src/list" as list-*;\n' +
      '@use "src/corners" as c;\n' +
      '@forward "src/x" with ($black: #000);\n',
  },
  {
    name: 'scss_import_multi_sync',
    language: 'scss',
    text:
      '@import "foo", "bar";\n' +
      '@import "dir/";\n' +
      '@import "_partial";\n' +
      '@import "foo.scss";\n' +
      '@import "foo.css";\n' +
      '@import url("foo");\n',
  },
  {
    name: 'scss_urls_sync',
    language: 'scss',
    text:
      '.a { background: url("foo"); background-image: url("sass:math"); }\n' +
      '.b { background: url(../img/x.png); }\n' +
      '.c { background: url("data:image/png;base64,AAAA"); }\n' +
      '.d { background: url("https://cdn.example.com/x.png"); }\n',
  },
  {
    name: 'less_imports_sync',
    language: 'less',
    text:
      '@import "foo.less";\n' +
      '@import (reference) "bar.less";\n' +
      '@import (css) url("baz.css");\n' +
      '@import url("qux");\n' +
      '@import "~pkg/x.less";\n' +
      '@import "https://cdn.example.com/y.less";\n',
  },
  {
    name: 'less_urls_sync',
    language: 'less',
    text:
      '.a { background: url(img.png); }\n' +
      '.b { background: url("~pkg/x.png"); }\n' +
      '.c { background: url("data:image/png;base64,AAAA"); }\n' +
      '.d { background: url(/root/a.png); }\n' +
      '@import "dir/";\n',
  },
  {
    name: 'less_import_multi_sync',
    language: 'less',
    text: '@import "foo", "bar";\n@import "baz" screen;\n',
  },
];

// ---------------------------------------------------------------------------
// Async fixtures: findDocumentLinks2 + in-memory fileSystemProvider.
// `fs: { files: [...], throws: [...] }`; `importAliases` configures
// `navigation.configure(settings?.importAliases)`.
// ---------------------------------------------------------------------------
const ROOT = 'file:///project';
const NODE_FOO = [
  'file:///project/node_modules/foo/package.json',
  'file:///project/node_modules/foo/hello.html',
  'file:///project/node_modules/foo/sub/a.css',
  'file:///project/node_modules/foo/grid.less',
];
const NODE_SCOPED = [
  'file:///project/node_modules/@scope/pkg/package.json',
  'file:///project/node_modules/@scope/pkg/x.css',
];
const NODE_BOOTSTRAP = [
  'file:///project/node_modules/bootstrap/package.json',
  'file:///project/node_modules/bootstrap/css/grid.css',
  'file:///project/node_modules/bootstrap/scss/grid.scss',
  'file:///project/node_modules/bootstrap/_grid.scss',
  'file:///project/node_modules/bootstrap/scss/theme/_index.scss',
];

const ASYNC_CASES = [
  {
    name: 'css_async_no_fs',
    language: 'css',
    text:
      '@import "theme.css";\n' +
      '@import url(data:text/css;base64,AAAA);\n' +
      '.a { background: url("images/bg.png"); }\n' +
      '@import "https://cdn.example.com/a.css";\n',
  },
  {
    name: 'css_async_tilde_modules',
    language: 'css',
    fs: { files: [...NODE_FOO, ...NODE_SCOPED, ...NODE_BOOTSTRAP] },
    recordStatCalls: true,
    text:
      '.a { background: url("~foo/hello.html"); }\n' +
      '.b { background: url("~foo/sub/a.css"); }\n' +
      '.c { background: url("~@scope/pkg/x.css"); }\n' +
      '.d { background: url("~bootstrap/css/grid.css"); }\n' +
      '.e { background: url("~/home.png"); }\n' +
      '.f { background: url("~missing/x.css"); }\n' +
      '.g { background: url("~foo"); }\n',
  },
  {
    name: 'css_async_tilde_from_subdir',
    language: 'css',
    documentUri: 'file:///project/styles/sub/main.css',
    fs: { files: [...NODE_FOO] },
    recordStatCalls: true,
    text:
      '.a { background: url("~foo/hello.html"); }\n' +
      '.b { background: url("~foo/sub/a.css"); }\n',
  },
  {
    name: 'css_async_tilde_outside_workspace',
    language: 'css',
    documentUri: 'file:///other/main.css',
    fs: { files: ['file:///other/node_modules/foo/package.json', 'file:///other/node_modules/foo/hello.html'] },
    recordStatCalls: true,
    text: '.a { background: url("~foo/hello.html"); }\n',
  },
  {
    name: 'css_async_module_stat_unknown',
    language: 'css',
    fs: { files: ['file:///project/styles/node_modules/foo/hello.html'] },
    recordStatCalls: true,
    text: '.a { background: url("~foo/hello.html"); }\n',
  },
  {
    name: 'css_async_import_aliases',
    language: 'css',
    fs: {
      files: [
        'file:///project/node_modules/bootstrap/css/grid.css',
        'file:///project/theme/vars.scss',
        'file:///project/src/imports/a.css',
      ],
    },
    importAliases: {
      'bootstrap/': 'node_modules/bootstrap/',
      'vars': 'theme/vars.scss',
      '@imports/': 'src/imports/',
    },
    recordStatCalls: true,
    text:
      '@import "bootstrap/css/grid.css";\n' +
      '@import "vars";\n' +
      '@import "@imports/a.css";\n' +
      '@import "missing.css";\n',
  },
  {
    name: 'css_async_root_and_relative_unchanged',
    language: 'css',
    fs: { files: ['file:///project/styles/theme.css'] },
    recordStatCalls: true,
    text: '@import "theme.css";\n@import "/root.css";\n@import "missing.css";\n',
  },
  {
    name: 'scss_async_partials',
    language: 'scss',
    fs: {
      files: [
        'file:///project/styles/_theme.scss',
        'file:///project/styles/foo.scss',
        'file:///project/styles/_foo.scss',
        'file:///project/styles/bar/index.scss',
        'file:///project/styles/baz/_index.scss',
        'file:///project/styles/only.css',
        'file:///project/styles/exact.sass',
        'file:///project/styles/_partial.scss',
        'file:///project/styles/dir/_index.scss',
        'file:///project/styles/with.css',
      ],
    },
    recordStatCalls: true,
    text:
      '@use "theme";\n' +
      '@import "foo";\n' +
      '@import "bar";\n' +
      '@import "baz";\n' +
      '@import "only";\n' +
      '@import "exact.sass";\n' +
      '@import "exact";\n' +
      '@import "missing";\n' +
      '@import "_partial";\n' +
      '@import "foo.scss";\n' +
      '@import "dir/";\n' +
      '@import "with.css";\n',
  },
  {
    name: 'scss_async_partial_only',
    language: 'scss',
    fs: { files: ['file:///project/styles/_theme.scss'] },
    recordStatCalls: true,
    text: '@import "theme";\n@use "theme";\n@forward "theme";\n',
  },
  {
    name: 'scss_async_sass_library',
    language: 'scss',
    fs: { files: ['file:///project/styles/_theme.scss'] },
    recordStatCalls: true,
    text:
      '@use "sass:math";\n' +
      '@use "sass:map";\n' +
      '@import "sass:list";\n' +
      '@forward "sass:meta";\n' +
      '@import "sass:";\n' +
      '@import "theme";\n',
  },
  {
    name: 'scss_async_modules',
    language: 'scss',
    fs: { files: [...NODE_BOOTSTRAP] },
    recordStatCalls: true,
    text:
      '@import "bootstrap/scss/grid";\n' +
      '@import "bootstrap/scss/grid.scss";\n' +
      '@import "~bootstrap/scss/grid";\n' +
      '@import "bootstrap/grid";\n' +
      '@import "bootstrap/theme";\n' +
      '@import "missing/grid";\n' +
      '.a { background: url("bootstrap/scss/grid"); }\n',
  },
  {
    name: 'scss_async_modules_scoped',
    language: 'scss',
    fs: { files: [...NODE_SCOPED] },
    recordStatCalls: true,
    text:
      '@import "~@scope/pkg/x.css";\n' +
      '@import "@scope/pkg/x.css";\n' +
      '@import "@scope/pkg/missing.css";\n',
  },
  {
    name: 'scss_async_module_from_subdir',
    language: 'scss',
    documentUri: 'file:///project/styles/sub/main.scss',
    fs: { files: [...NODE_FOO] },
    recordStatCalls: true,
    text: '@import "foo/sub/a.css";\n',
  },
  {
    name: 'scss_async_stat_throw',
    language: 'scss',
    fs: {
      files: ['file:///project/styles/_theme.scss'],
      throws: ['file:///project/styles/theme.scss'],
    },
    recordStatCalls: true,
    text: '@import "theme";\n',
  },
  {
    name: 'scss_async_encoded_and_space',
    language: 'scss',
    fs: {
      files: [
        'file:///project/styles/a b.scss',
        'file:///project/styles/é.scss',
        'file:///project/styles/_café.scss',
      ],
    },
    recordStatCalls: true,
    text:
      '@import "a%20b";\n' +
      '@import "a b";\n' +
      '@import "é";\n' +
      '@import "café";\n',
  },
  {
    name: 'scss_async_alias',
    language: 'scss',
    fs: {
      files: [
        'file:///project/node_modules/bootstrap/_grid.scss',
        'file:///project/theme/vars.scss',
      ],
    },
    importAliases: {
      'bootstrap/': 'node_modules/bootstrap/',
      'vars': 'theme/vars.scss',
      'src/': 'lib/src/',
    },
    recordStatCalls: true,
    text:
      '@import "bootstrap/grid";\n' +
      '@import "vars";\n' +
      '@import "src/thing";\n',
  },
  {
    name: 'less_async_imports',
    language: 'less',
    fs: {
      files: [
        'file:///project/styles/foo.less',
        'file:///project/styles/bar.less',
        'file:///project/node_modules/foo/package.json',
        'file:///project/node_modules/foo/grid.less',
        'file:///project/node_modules/foo/missing-not.less',
        'file:///project/node_modules/bootstrap/package.json',
        'file:///project/node_modules/bootstrap/css/grid.css',
      ],
    },
    recordStatCalls: true,
    text:
      '@import "foo";\n' +
      '@import "foo.less";\n' +
      '@import "missing.less";\n' +
      '@import (reference) "bar";\n' +
      '@import "~foo/grid.less";\n' +
      '@import "~foo/missing.less";\n' +
      '@import "bootstrap/css/grid.css";\n' +
      '@import "~@missing/x.css";\n' +
      '@import (css) url("baz.css");\n' +
      '.a { background: url("~foo/grid.less"); }\n' +
      '.b { background: url("foo"); }\n',
  },
  {
    name: 'less_async_alias',
    language: 'less',
    fs: { files: ['file:///project/node_modules/bootstrap/css/grid.css'] },
    importAliases: { 'bootstrap/': 'node_modules/bootstrap/' },
    recordStatCalls: true,
    text: '@import "bootstrap/css/grid.css";\n',
  },
  {
    name: 'scss_async_tilde_home',
    language: 'scss',
    fs: { files: ['file:///project/styles/~/home.scss'] },
    recordStatCalls: true,
    text: '@import "~/home";\n@import "~";\n',
  },
  {
    name: 'scss_async_use_forward_variants',
    language: 'scss',
    fs: {
      files: [
        'file:///project/styles/_theme.scss',
        'file:///project/src/_list.scss',
        'file:///project/styles/src/corners/_index.scss',
      ],
    },
    recordStatCalls: true,
    text:
      '@use "theme" as t;\n' +
      '@forward "src/list" as list-*;\n' +
      '@use "src/corners" as c;\n' +
      '@use "sass:math";\n' +
      '@forward "missing" show foo;\n',
  },
];

// Direct `toPathVariations` expectations (upstream module-local function copy).
const PATH_VARIATION_TARGETS = [
  'a.css',
  'a.scss',
  'a',
  'dir/a',
  '_a',
  'dir/_a',
  'a/',
  'dir/a/',
  'a.scss',
  'file:///project/styles/theme',
  'file:///project/styles/theme.scss',
  'file:///project/styles/_theme',
  'file:///project/styles/_theme.scss',
  'file:///project/styles/theme/',
  'file:///project/styles/theme.css',
  'file:///project/styles/sub/_index.scss',
  'file:///project/styles/a b',
  'file:///project/styles/a%20b',
  'http://example.com/x/y',
  'untitled:theme',
  'file:///project/styles/a.sass',
  'file:///project/styles/a.scss.css',
];

async function main() {
  const out = {
    meta: {
      cssLanguageServiceVersion: cssServicePkg.version,
      monacoVersion: checkoutPkg.version,
      vscodeUriVersion: JSON.parse(
        fs.readFileSync(
          path.join(checkout, 'node_modules/vscode-uri/package.json'),
          'utf8'
        )
      ).version,
      api:
        'getCSSLanguageService / getSCSSLanguageService / getLESSLanguageService / ' +
        'findDocumentLinks / findDocumentLinks2 / SCSSNavigation.toPathVariations / ' +
        'CSSNavigation.resolveReference / VS Code getDocumentContext',
      captureScript: 'tools/capture_css_document_links.mjs',
      coordinates: '1-based [startLine, startColumn, endLine, endColumn]',
      notes: [
        'findDocumentLinks (sync) resolves only through the VS Code CSS DocumentContext; it does not use fileSystemProvider, SCSS path variations or the sass: short-circuit.',
        'findDocumentLinks2 (async) drops a link when resolveReference returns undefined (sass: targets; ~module targets without a resolvable package) and otherwise always pushes the resolved reference (falling back to the plain context resolution).',
        'Ranges are upstream node ranges: quoted @import strings and quoted url() arguments include the quotes; unquoted url(...) ranges cover the trimmed URL text.',
        'The in-memory file system stat() returns {type:1,size:10} for listed files, throws for listed throws, and {type:0,size:-1} (Unknown) otherwise; statCalls records the exact probe order.',
        'The DocumentContext is a literal JS port of VS Code getDocumentContext(documentUri, workspaceFolders).',
        'toPathVariations is a verbatim copy of the module-local upstream function in services/scssNavigation.js.',
      ],
    },
    syncCases: [],
    asyncCases: [],
    pathVariationCases: [],
  };

  for (const fixture of SYNC_CASES) {
    const documentUri = fixture.documentUri || DEFAULT_URI[fixture.language];
    const workspaceFolders =
      fixture.workspaceFolders !== undefined
        ? fixture.workspaceFolders
        : [ROOT];
    const document = TextDocument.create(
      documentUri,
      fixture.language,
      1,
      fixture.text
    );
    const service = createService(fixture.language);
    const stylesheet = service.parseStylesheet(document);
    const context = getDocumentContext(documentUri, workspaceFolders);
    const links = service.findDocumentLinks(document, stylesheet, context);
    out.syncCases.push({
      name: fixture.name,
      language: fixture.language,
      text: fixture.text,
      documentUri,
      workspaceFolders,
      links: links.map(linkToJson),
    });
  }

  for (const fixture of ASYNC_CASES) {
    const documentUri = fixture.documentUri || DEFAULT_URI[fixture.language];
    const workspaceFolders =
      fixture.workspaceFolders !== undefined
        ? fixture.workspaceFolders
        : [ROOT];
    const document = TextDocument.create(
      documentUri,
      fixture.language,
      1,
      fixture.text
    );
    const memoryFs = makeFs(fixture.fs);
    const service = createService(fixture.language, {
      fileSystemProvider: fixture.fs ? memoryFs.provider : undefined,
    });
    if (fixture.importAliases) {
      service.configure({ importAliases: fixture.importAliases });
    }
    const stylesheet = service.parseStylesheet(document);
    const context = getDocumentContext(documentUri, workspaceFolders);
    const links = await service.findDocumentLinks2(
      document,
      stylesheet,
      context
    );
    const entry = {
      name: fixture.name,
      language: fixture.language,
      text: fixture.text,
      documentUri,
      workspaceFolders,
      links: links.map(linkToJson),
    };
    if (fixture.fs) entry.fs = fixture.fs;
    if (fixture.importAliases) entry.importAliases = fixture.importAliases;
    if (fixture.recordStatCalls) entry.statCalls = memoryFs.statCalls;
    out.asyncCases.push(entry);
  }

  for (const target of PATH_VARIATION_TARGETS) {
    out.pathVariationCases.push({
      target,
      variations: toPathVariations(target),
    });
  }

  fs.writeFileSync(outFile, JSON.stringify(out, null, 2) + '\n');
  console.log(
    `captured ${out.syncCases.length} sync cases, ${out.asyncCases.length} async cases, ` +
      `${out.pathVariationCases.length} path variation cases -> ${outFile}`
  );
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
