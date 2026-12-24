#!/usr/bin/env node
// Captures the upstream navigation oracle for SCSS / LESS (plus CSS sanity,
// wave143).
//
// Upstream: Monaco 0.57.0 drives `vscode-css-languageservice@6.2.14` from the
// Monaco checkout's `node_modules`. The three language services expose the
// same navigation surface (`services/cssNavigation.js` + `scssNavigation.js`
// + `parser/cssSymbolScope.js`):
//
//   findDefinition(document, position, stylesheet)
//   findReferences(document, position, stylesheet)
//   findDocumentHighlights(document, position, stylesheet)
//   prepareRename(document, position, stylesheet)
//   doRename(document, position, newName, stylesheet)
//
// SCSS / LESS differ from plain CSS through the parser AST built by
// `SCSSParser` / `LESSParser` and the shared `Symbols` scope builder:
//
//   * `VariableDeclaration` (`$x: value` / `@x: value`), `Variable` (`$x` /
//     `@x`) and `FunctionParameter` symbols are registered in the enclosing
//     `Declarations` scope; `FunctionDeclaration` (`@function`) and
//     `MixinDeclaration` (`@mixin mx` / `.mx` / `#mx`) register their
//     identifier text as Function / Mixin symbols; `@for` / `@each` register
//     loop bindings in the body `Declarations` scope;
//   * `MixinReference` (`@include mx(...)` / `.mx(...)`) and function-call
//     identifiers carry `referenceTypes` ([Mixin] / [Function]); LESS
//     argument-less mixin references carry [Mixin, Rule];
//   * `Symbols.findSymbolFromNode` promotes an `Interpolation` node to its
//     parent before resolving; named mixin/function arguments are
//     `FunctionArgument` nodes whose `Variable` identifier is a child;
//   * `internalFindSymbol` redirects a `FunctionParameter` node into the
//     enclosing body's `Declarations` scope and a `FunctionArgument` node
//     into the called function's `Declarations` scope.
//
// Every offset of every fixture is captured (one case per position), with the
// full navigation result:
//   definition / highlights (range + kind) / references / prepareRename /
//   rename (literal `RENAME_TO` replacement).
//
// The port implements a contained wave143 slice in `css_navigation.dart` /
// `css_navigation_ast.dart` / `css_scss_less_parser.dart`-AST adapters;
// every case asserts exact upstream parity. Wave147 closed the last
// `covered:false` fixture (LESS block-level `&:extend(.foo);`).
//
// Usage (from anywhere):
//   node test/monaco/languages/css/tools/capture_scss_less_navigation.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../capture_scss_less_navigation.mjs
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
const cssServicePkg = require('vscode-css-languageservice/package.json');
const checkoutPkg = require(path.join(checkout, 'package.json'));
const { TextDocument } = ls;

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  'reference',
  'upstream_scss_less_navigation_reference.json'
);

const RENAME_TO = 'renamedName';

function createService(languageId) {
  const options = { useDefaultDataProvider: true };
  if (languageId === 'scss') return ls.getSCSSLanguageService(options);
  if (languageId === 'less') return ls.getLESSLanguageService(options);
  return ls.getCSSLanguageService(options);
}

function createDocument(fixture) {
  return TextDocument.create(
    `file:///test.${fixture.language}`,
    fixture.language,
    1,
    fixture.text
  );
}

function rangeFromLsp(r) {
  return [
    r.start.line + 1,
    r.start.character + 1,
    r.end.line + 1,
    r.end.character + 1,
  ];
}

function allPositions(text) {
  const positions = [];
  const lines = text.split('\n');
  for (let line = 0; line < lines.length; line++) {
    const content = lines[line].endsWith('\r')
      ? lines[line].slice(0, -1)
      : lines[line];
    for (let column = 1; column <= content.length; column++) {
      positions.push([line + 1, column]);
    }
  }
  return positions;
}

// Fixtures cover SCSS/LESS navigation symbols plus CSS sanity. Names are used
// by the Dart test reasons; keep them stable.
const FIXTURES = [
  // ---- CSS sanity (full 48-fixture CSS navigation oracle stays in
  // upstream_css_reference.json; these only prove the shared core still runs
  // the plain CSS path). ----
  {
    name: 'css_basic',
    language: 'css',
    text:
      'a { color: red; }\n' +
      '.b { color: blue; }\n' +
      '.foo { color: #abc; }\n' +
      '.foo { width: 10px; }\n',
  },
  {
    name: 'css_custom_keyframes',
    language: 'css',
    text:
      ':root { --main: #fff; --x: 1px; }\n' +
      'a { color: var(--main, red); width: var(--x); }\n' +
      '@keyframes fade { from { opacity: 0; } 50% { opacity: .5; } }\n' +
      'a { animation: fade 1s; animation-name: fade; }\n',
  },
  {
    name: 'css_import',
    language: 'css',
    text:
      '@import "a.css";\n' +
      '@import url("b.css");\n' +
      'a { color: red; }\n',
  },

  // ---- SCSS variables ----
  {
    name: 'scss_variables',
    language: 'scss',
    text:
      '$c: red;\n' +
      '$size: 2px !default;\n' +
      '$pad: 4px !global;\n' +
      '.a {\n' +
      '  $c: blue;\n' +
      '  color: $c;\n' +
      '  border: $size solid $c;\n' +
      '  padding: $pad;\n' +
      '}\n' +
      '.b { color: $c; width: $size; }\n',
  },

  // ---- SCSS mixins / include (params, default values, named args) ----
  {
    name: 'scss_mixins',
    language: 'scss',
    text:
      '@mixin mx($a, $b: 2px) {\n' +
      '  color: $a;\n' +
      '  border: $b;\n' +
      '}\n' +
      '.a { @include mx(1px, $b: 3px); }\n' +
      '.b { @include mx(2px); }\n',
  },

  // ---- SCSS functions / calls / named args / @return ----
  {
    name: 'scss_functions',
    language: 'scss',
    text:
      '@function fn($x, $y: 2px) {\n' +
      '  @return $x * $y;\n' +
      '}\n' +
      '.a { width: fn(1px); height: fn(1px, 4px); }\n' +
      '.b { margin: fn($y: 3px, $x: 2px); }\n',
  },

  // ---- SCSS @for / @each loop bindings ----
  {
    name: 'scss_loops',
    language: 'scss',
    text:
      '$items: a b;\n' +
      '@for $i from 1 through 3 {\n' +
      '  .item-#{$i} { width: $i * 1px; }\n' +
      '}\n' +
      '@each $k, $v in $items {\n' +
      '  .#{$k} { color: $v; }\n' +
      '}\n',
  },

  // ---- SCSS placeholders, @extend and rule symbols ----
  {
    name: 'scss_placeholders_extend',
    language: 'scss',
    text:
      '%ph { color: red; }\n' +
      '.foo { @extend %ph; }\n' +
      '.bar { @extend .foo; }\n' +
      '.foo { color: blue; }\n' +
      '.bar { color: green; }\n',
  },

  // ---- SCSS interpolation (selectors + variable refs) ----
  {
    name: 'scss_interpolation',
    language: 'scss',
    text:
      '$name: item;\n' +
      '.#{$name} { color: $name; }\n' +
      '.a-#{$name} { color: red; }\n' +
      '%#{$name}-ph { color: red; }\n',
  },

  // ---- SCSS @import / @use / @forward at-rule shapes ----
  {
    name: 'scss_import_use',
    language: 'scss',
    text:
      '@import "foo";\n' +
      '@import "bar";\n' +
      '@use "sass:math";\n' +
      '@forward "x";\n' +
      '.a { color: red; }\n',
  },

  // ---- SCSS mixin content blocks (`using (...)`) ----
  {
    name: 'scss_mixin_content',
    language: 'scss',
    text:
      '@mixin wrapper($w: 1px) {\n' +
      '  width: $w;\n' +
      '  @content;\n' +
      '}\n' +
      '.a { @include wrapper(2px) using ($c: red) { color: $c; } }\n',
  },

  // ---- SCSS custom properties + keyframes/animation ----
  {
    name: 'scss_custom_keyframes',
    language: 'scss',
    text:
      '.a {\n' +
      '  --x: 1px;\n' +
      '  color: var(--x);\n' +
      '}\n' +
      '@keyframes fade { from { opacity: 0; } to { opacity: 1; } }\n' +
      '.a { animation: fade 1s; animation-name: fade; }\n',
  },

  // ---- SCSS control at-rules / debug / return ----
  {
    name: 'scss_control',
    language: 'scss',
    text:
      '@if $cond { .a { color: red; } } @else { .b { color: blue; } }\n' +
      '@while $i > 0 { .c { width: $i; } }\n' +
      '@debug $x;\n' +
      '@return $x;\n',
  },

  // ---- SCSS nested properties (wave147: covered parity) ----
  {
    name: 'scss_nested_props',
    language: 'scss',
    text:
      '.a {\n' +
      '  font: {\n' +
      '    family: serif;\n' +
      '    size: 12px;\n' +
      '  }\n' +
      '}\n',
  },

  // ---- SCSS @media / @supports preludes (wave147: covered parity) ----
  {
    name: 'scss_media_supports',
    language: 'scss',
    text:
      '@media screen and (min-width: 1px) { .m { color: red; } }\n' +
      '@supports (display: grid) { .s { display: grid; } }\n' +
      '.m { color: blue; }\n',
  },

  // ---- SCSS module namespaces (`as`, `with`, module members) ----
  {
    name: 'scss_module_namespace',
    language: 'scss',
    text:
      '@use "theme" as t;\n' +
      '@use "math" as m with ($primary: red);\n' +
      '.a { color: t.$primary; width: m.div(1px, 2px); }\n',
  },

  // ---- SCSS @at-root (wave147: covered parity) ----
  {
    name: 'scss_at_root',
    language: 'scss',
    text:
      '@at-root .x { color: red; }\n' +
      '.x { color: blue; }\n',
  },

  // ---- SCSS @extend !optional ----
  {
    name: 'scss_extends_optional',
    language: 'scss',
    text:
      '.a { color: red; }\n' +
      '.b { @extend .a !optional; }\n',
  },

  // ---- SCSS import list / forward alias ----
  {
    name: 'scss_import_multi',
    language: 'scss',
    text:
      '@import "foo", "bar";\n' +
      '@forward "x" as x-*;\n' +
      '.a { color: red; }\n',
  },

  // ---- SCSS nested rule scopes + forward-declared mixin ----
  {
    name: 'scss_nested_scope',
    language: 'scss',
    text:
      '$c: red;\n' +
      '.a {\n' +
      '  $c: blue;\n' +
      '  .b { color: $c; }\n' +
      '  @include m(1px);\n' +
      '}\n' +
      '@mixin m($x) { width: $x; }\n',
  },

  // ---- SCSS function-local variable ----
  {
    name: 'scss_function_local',
    language: 'scss',
    text:
      '@function f($x) {\n' +
      '  $y: $x * 2;\n' +
      '  @return $y + 1;\n' +
      '}\n' +
      '.a { width: f(2px); }\n',
  },

  // ---- SCSS multiple @extend targets ----
  {
    name: 'scss_extend_multi',
    language: 'scss',
    text:
      '.a { color: red; }\n' +
      '.b { color: blue; }\n' +
      '.c { @extend .a, .b; }\n',
  },

  // ---- LESS mixin default parameters / named argument ----
  {
    name: 'less_mixin_defaults',
    language: 'less',
    text:
      '.mx(@a: 1px; @b: red) {\n' +
      '  color: @a;\n' +
      '  background: @b;\n' +
      '}\n' +
      '.a { .mx(); .mx(@b: blue); }\n',
  },

  // ---- LESS variables ----
  {
    name: 'less_variables',
    language: 'less',
    text:
      '@c: red;\n' +
      '@size: 2px;\n' +
      '.a {\n' +
      '  @c: blue;\n' +
      '  color: @c;\n' +
      '  border: @size solid @c;\n' +
      '}\n' +
      '.b { color: @c; width: @size; }\n',
  },

  // ---- LESS mixins (params, defaults, named args, #id mixins) ----
  {
    name: 'less_mixins',
    language: 'less',
    text:
      '.mx(@a; @b: 2px) {\n' +
      '  color: @a;\n' +
      '  border: @b;\n' +
      '}\n' +
      '.a { .mx(1px; @b: 3px); }\n' +
      '.b { .mx(1px); }\n' +
      '#idmix(@a) { width: @a; }\n' +
      '.c { #idmix(2px); }\n',
  },

  // ---- LESS argument-less mixin references (`.mx()` / `.mx`) ----
  {
    name: 'less_mixin_noargs',
    language: 'less',
    text:
      '.mx() { color: red; }\n' +
      '.a { .mx(); }\n' +
      '.b { .mx; }\n',
  },

  // ---- LESS function calls (built-in and unknown) ----
  {
    name: 'less_functions',
    language: 'less',
    text:
      '.a { color: darken(#fff, 10%); width: percentage(0.5); height: foo(1px); }\n' +
      '.b { color: #fff; }\n',
  },

  // ---- LESS imports ----
  {
    name: 'less_imports',
    language: 'less',
    text:
      '@import "foo.less";\n' +
      '@import (reference) "bar.less";\n' +
      '.a { color: red; }\n',
  },

  // ---- LESS selector node shapes ----
  {
    name: 'less_selectors',
    language: 'less',
    text:
      'a { color: red; }\n' +
      '#id { color: blue; }\n' +
      '.x.y:hover > z { color: green; }\n' +
      'a { color: #abc; }\n',
  },

  // ---- LESS guards (wave147: covered parity) ----
  {
    name: 'less_guard',
    language: 'less',
    text:
      '.m(@a) when (@a > 0) { color: @a; }\n' +
      '.a { .m(1px); }\n',
  },

  // ---- LESS namespace mixin references (wave147: covered parity) ----
  {
    name: 'less_namespace',
    language: 'less',
    text:
      '#ns { .m(@a) { color: @a; } }\n' +
      '.a { #ns > .m(1px); }\n',
  },

  // ---- LESS :extend selector syntax ----
  {
    name: 'less_extend',
    language: 'less',
    text:
      '.foo { color: red; }\n' +
      '.bar:extend(.foo) { color: blue; }\n',
  },

  // ---- LESS `&:extend(...)` inside a block ----
  {
    name: 'less_extend_block',
    language: 'less',
    text:
      '.foo { color: red; }\n' +
      '.qux { &:extend(.foo); }\n',
  },

  // ---- LESS lookup (wave147: covered parity) ----
  {
    name: 'less_lookup',
    language: 'less',
    text:
      '@map: { key: value; };\n' +
      '.a { color: @map[key]; }\n',
  },

  // ---- wave153: @at-root selector variants, selector-level LESS guards,
  // SCSS module preludes / module members ----
  {
    name: 'wave153_scss_at_root_variants',
    language: 'scss',
    text:
      '@at-root .x-#{$k} { color: red; }\n' +
      '@at-root (without: media) { .a { color: red; } }\n' +
      '@at-root (with: rule) .b:hover > .c, .d .e { color: blue; }\n' +
      '@at-root .f, .g { color: green; }\n',
  },
  {
    name: 'wave153_less_guard_selector_conditions',
    language: 'less',
    text:
      '.a when (@x), (@y) and not (@z) { color: red; }\n' +
      '.outer { .b when (@x) and (@y) { color: blue; } }\n' +
      '.l when not (@mode = dark) { color: white; }\n',
  },
  {
    name: 'wave153_scss_module_preludes',
    language: 'scss',
    text:
      '@use "x" as m with ($a: red !default);\n' +
      '@forward "y" as y-* with ($c: blue);\n' +
      '@forward "z" show $a, b;\n' +
      '@forward "w" hide $e, f;\n' +
      '.a { color: m.$a; @include m.f(1); @include m.g; }\n',
  },
];

function captureFixture(fixture) {
  const service = createService(fixture.language);
  const doc = createDocument(fixture);
  const stylesheet = service.parseStylesheet(doc);
  const positions = allPositions(fixture.text);
  const cases = [];
  for (const [line, column] of positions) {
    const position = { line: line - 1, character: column - 1 };
    const definition = service.findDefinition(doc, position, stylesheet);
    const highlights = service.findDocumentHighlights(
      doc,
      position,
      stylesheet
    );
    const references = service.findReferences(doc, position, stylesheet);
    const prepare = service.prepareRename(doc, position, stylesheet);
    const rename = service.doRename(doc, position, RENAME_TO, stylesheet);
    cases.push({
      position: [line, column],
      definition: definition ? rangeFromLsp(definition.range) : null,
      highlights: highlights.map((h) => ({
        range: rangeFromLsp(h.range),
        kind: h.kind,
      })),
      references: references.map((r) => rangeFromLsp(r.range)),
      prepareRename: prepare ? rangeFromLsp(prepare) : null,
      rename: (rename.changes[doc.uri] || []).map((e) => ({
        range: rangeFromLsp(e.range),
        newText: e.newText,
      })),
    });
  }
  return { positions, cases };
}

const reference = {
  meta: {
    cssLanguageServiceVersion: cssServicePkg.version,
    monacoVersion: checkoutPkg.version,
    api:
      'getCSSLanguageService / getSCSSLanguageService / getLESSLanguageService / ' +
      'findDefinition / findReferences / findDocumentHighlights / prepareRename / doRename',
    captureScript: 'tools/capture_scss_less_navigation.mjs',
    renameTo: RENAME_TO,
    notes: [
      'Every character offset of every fixture is captured (allPositions), one case per position, with the full navigation result.',
      'Upstream navigation walks the SCSS/LESS parser AST through parser/cssSymbolScope.js: variable declarations/parameters/loop bindings in Declarations scopes; @mixin/@function identifiers as Mixin/Function symbols; MixinReference/function identifiers carry referenceTypes; FunctionArgument named-argument Variables; Interpolation promoted to its parent in findSymbolFromNode; FunctionParameter/FunctionArgument scope redirection in internalFindSymbol.',
      'wave147 closed the last parser-shape deviation (LESS block-level `&:extend(.foo);`); every captured fixture now matches upstream, so there are no covered:false navigation fixtures.',
      'wave153 adds three fixtures (37 total): SCSS `@at-root` interpolation / query and comma selector variants (upstream models each at-root header as a Ruleset selector), LESS selector-level guard conditions (`when` comma / `and` / `not`), and SCSS module preludes (`@use ... with`, `@forward ... as/with/show/hide`, module members and `@include module.mixin`).',
    ],
  },
  fixtures: FIXTURES.map((fixture) => {
    const { positions, cases } = captureFixture(fixture);
    return {
      name: fixture.name,
      language: fixture.language,
      text: fixture.text,
      positions,
      covered: true,
      cases,
    };
  }),
};

// One case per line keeps the reference diffable and compact.
function serialize(value) {
  const fixtures = value.fixtures
    .map((fixture) => {
      const cases = fixture.cases
        .map((item) => `        ${JSON.stringify(item)}`)
        .join(',\n');
      const fields = [
        '    {',
        `      "name": ${JSON.stringify(fixture.name)},`,
        `      "language": ${JSON.stringify(fixture.language)},`,
        `      "text": ${JSON.stringify(fixture.text)},`,
        `      "positions": ${JSON.stringify(fixture.positions)},`,
        `      "covered": ${JSON.stringify(fixture.covered)},`,
        '      "cases": [',
        cases,
        '      ]',
        '    }',
      ].filter((line) => line !== null);
      return fields.join('\n');
    })
    .join(',\n');
  const meta = JSON.stringify(value.meta, null, 2);
  return (
    '{\n' +
    `  "meta": ${meta.replace(/\n/g, '\n  ')},\n` +
    `  "fixtures": [\n${fixtures}\n  ]\n` +
    '}\n'
  );
}

fs.writeFileSync(outFile, serialize(reference));
const counts = {
  fixtures: reference.fixtures.length,
  coveredFixtures: reference.fixtures.filter((f) => f.covered).length,
  deviationFixtures: reference.fixtures.filter((f) => !f.covered).length,
  cases: reference.fixtures.reduce((sum, f) => sum + f.cases.length, 0),
  css: reference.fixtures.filter((f) => f.language === 'css').length,
  scss: reference.fixtures.filter((f) => f.language === 'scss').length,
  less: reference.fixtures.filter((f) => f.language === 'less').length,
};
console.log(`wrote ${outFile}`, counts);
