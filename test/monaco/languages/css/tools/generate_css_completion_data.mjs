#!/usr/bin/env node
// Generates lib/src/monaco/languages/css/css_completion_data.dart from the
// upstream CSS data + language-fact tables shipped with
// vscode-css-languageservice (the same package Monaco 0.57's CSS worker uses).
//
// Usage:
//   node test/monaco/languages/css/tools/generate_css_completion_data.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../generate_css_completion_data.mjs
//
// The generated file is committed; Dart tests never run Node. It keeps the
// upstream data in its provider order (completion item order depends on it)
// and every field the upstream `getEntryDescription` / completion code reads:
// description, status, relevance, syntax, browsers, references, restrictions
// and value enums.

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const dataPkg = require('vscode-css-languageservice/package.json');
const cssData = require('vscode-css-languageservice/lib/umd/data/webCustomData.js').cssData;
const builtin = require('vscode-css-languageservice/lib/umd/languageFacts/builtinData.js');
const colorsModule = require('vscode-css-languageservice/lib/umd/languageFacts/colors.js');
const checkoutPkg = require(path.join(checkout, 'package.json'));

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(
  here,
  '..',
  '..',
  '..',
  '..',
  '..',
  'lib',
  'src',
  'monaco',
  'languages',
  'css',
  'css_completion_data.dart'
);

function dartString(s) {
  // JSON escaping produces a valid Dart double-quoted literal; `$` must be
  // escaped because it starts interpolation.
  return JSON.stringify(String(s)).replaceAll('$', '\\$');
}

function dartList(items, itemFn) {
  if (items.length === 0) return 'const <String>[]';
  return `<String>[${items.map(dartString).join(', ')}]`;
}

function renderReferences(refs) {
  if (!refs || refs.length === 0) return null;
  return `<CssDataReference>[${refs
    .map(
      (r) =>
        `CssDataReference(name: ${dartString(r.name)}, url: ${dartString(r.url)})`
    )
    .join(', ')}]`;
}

function renderValue(v) {
  const parts = [`name: ${dartString(v.name)}`];
  if (v.description) parts.push(`description: ${dartString(v.description)}`);
  if (v.browsers && v.browsers.length) {
    parts.push(`browsers: ${dartList(v.browsers)}`);
  }
  if (v.references && v.references.length) {
    parts.push(`references: ${renderReferences(v.references)}`);
  }
  return `CssValueData(${parts.join(', ')})`;
}

function renderEntry(e) {
  const parts = [`name: ${dartString(e.name)}`];
  if (e.description) parts.push(`description: ${dartString(e.description)}`);
  if (e.status) parts.push(`status: ${dartString(e.status)}`);
  if (typeof e.relevance === 'number') parts.push(`relevance: ${e.relevance}`);
  if (e.syntax) parts.push(`syntax: ${dartString(e.syntax)}`);
  if (e.browsers && e.browsers.length) {
    parts.push(`browsers: ${dartList(e.browsers)}`);
  }
  if (e.references && e.references.length) {
    parts.push(`references: ${renderReferences(e.references)}`);
  }
  if (e.restrictions && e.restrictions.length) {
    parts.push(`restrictions: ${dartList(e.restrictions)}`);
  }
  if (e.values && e.values.length) {
    parts.push(`values: <CssValueData>[${e.values.map(renderValue).join(', ')}]`);
  }
  return `CssDataEntry(${parts.join(', ')})`;
}

function renderMap(map) {
  return Object.entries(map)
    .map(
      ([key, value]) => `  ${dartString(key)}: ${dartString(value)},`
    )
    .join('\n');
}

const props = cssData.properties ?? [];
const atDirectives = cssData.atDirectives ?? [];
const pseudoClasses = cssData.pseudoClasses ?? [];
const pseudoElements = cssData.pseudoElements ?? [];

const colorFunctions = colorsModule.colorFunctions;
const colorKeywords = colorsModule.colorKeywords;
const colors = Object.entries(colorsModule.colors);
const units = builtin.units;

const content = `// GENERATED FILE — do not edit by hand.
//
// Regenerate with:
//   node test/monaco/languages/css/tools/generate_css_completion_data.mjs
//
// Source: vscode-css-languageservice@${dataPkg.version} (shipped in the local
// monaco-editor ${checkoutPkg.version} checkout), which is what Monaco's CSS
// worker uses: \`data/webCustomData.js\`, \`languageFacts/builtinData.js\` and
// \`languageFacts/colors.js\`. The package is MIT licensed:
//
//   Copyright (c) Microsoft Corporation. All rights reserved.
//   Licensed under the MIT License.
//
// Extracted data (provider order preserved; completion item order depends on
// it):
//   * properties (${props.length}) with description, status, relevance, syntax,
//     browser support, references, restrictions and value enums;
//   * at-directives (${atDirectives.length}), pseudo-classes (${pseudoClasses.length})
//     and pseudo-elements (${pseudoElements.length}) with the same documentation
//     fields;
//   * language facts: CSS-wide keywords/functions, units per restriction kind,
//     color functions/keywords, image/timing/shape/box/position/repeat/line
//     keyword tables, HTML5/SVG element names and page box directives.
//
// Named colors stay in \`css_data.dart\` (\`cssNamedColors\`).

/// One reference link on a CSS data entry (upstream \`IReference\`).
class CssDataReference {
  const CssDataReference({required this.name, required this.url});

  final String name;
  final String url;
}

/// A property value enum entry (upstream \`IValueData\`).
class CssValueData {
  const CssValueData({
    required this.name,
    this.description,
    this.browsers = const <String>[],
    this.references = const <CssDataReference>[],
  });

  final String name;
  final String? description;
  final List<String> browsers;
  final List<CssDataReference> references;
}

/// One property / at-directive / pseudo entry (upstream \`IPropertyData\` etc.).
class CssDataEntry {
  const CssDataEntry({
    required this.name,
    this.description,
    this.status,
    this.relevance,
    this.syntax,
    this.browsers = const <String>[],
    this.references = const <CssDataReference>[],
    this.restrictions = const <String>[],
    this.values = const <CssValueData>[],
  });

  final String name;
  final String? description;
  final String? status;
  final int? relevance;
  final String? syntax;
  final List<String> browsers;
  final List<CssDataReference> references;
  final List<String> restrictions;
  final List<CssValueData> values;
}

/// Upstream default data provider properties, in provider order.
const List<CssDataEntry> cssPropertyEntries = <CssDataEntry>[
${props.map(renderEntry).join(',\n')},
];

/// Upstream default data provider at-directives, in provider order.
const List<CssDataEntry> cssAtDirectiveEntries = <CssDataEntry>[
${atDirectives.map(renderEntry).join(',\n')},
];

/// Upstream default data provider pseudo-classes, in provider order.
const List<CssDataEntry> cssPseudoClassEntries = <CssDataEntry>[
${pseudoClasses.map(renderEntry).join(',\n')},
];

/// Upstream default data provider pseudo-elements, in provider order.
const List<CssDataEntry> cssPseudoElementEntries = <CssDataEntry>[
${pseudoElements.map(renderEntry).join(',\n')},
];

/// CSS-wide keywords (upstream \`languageFacts.cssWideKeywords\`).
const Map<String, String> cssWideKeywords = <String, String>{
${renderMap(builtin.cssWideKeywords)}
};

/// CSS-wide functions (upstream \`languageFacts.cssWideFunctions\`).
const Map<String, String> cssWideFunctions = <String, String>{
${renderMap(builtin.cssWideFunctions)}
};

/// Units per restriction kind (upstream \`languageFacts.units\`).
const Map<String, List<String>> cssUnits = <String, List<String>>{
${Object.entries(units)
  .map(([kind, values]) => `  ${dartString(kind)}: ${dartList(values)},`)
  .join('\n')}
};

/// Position keywords (upstream \`languageFacts.positionKeywords\`).
const Map<String, String> cssPositionKeywords = <String, String>{
${renderMap(builtin.positionKeywords)}
};

/// Background repeat style keywords.
const Map<String, String> cssRepeatStyleKeywords = <String, String>{
${renderMap(builtin.repeatStyleKeywords)}
};

/// Border line style keywords.
const Map<String, String> cssLineStyleKeywords = <String, String>{
${renderMap(builtin.lineStyleKeywords)}
};

/// Border line width keywords.
const List<String> cssLineWidthKeywords = ${dartList(builtin.lineWidthKeywords)};

/// Background box keywords.
const Map<String, String> cssBoxKeywords = <String, String>{
${renderMap(builtin.boxKeywords)}
};

/// Geometry box keywords.
const Map<String, String> cssGeometryBoxKeywords = <String, String>{
${renderMap(builtin.geometryBoxKeywords)}
};

/// Image functions (upstream \`languageFacts.imageFunctions\`).
const Map<String, String> cssImageFunctions = <String, String>{
${renderMap(builtin.imageFunctions)}
};

/// Transition timing functions.
const Map<String, String> cssTransitionTimingFunctions = <String, String>{
${renderMap(builtin.transitionTimingFunctions)}
};

/// Basic shape functions.
const Map<String, String> cssBasicShapeFunctions = <String, String>{
${renderMap(builtin.basicShapeFunctions)}
};

/// Color functions (upstream \`languageFacts.colorFunctions\`).
class CssColorFunction {
  const CssColorFunction({
    required this.label,
    required this.func,
    required this.insertText,
    required this.description,
  });

  final String label;
  final String func;
  final String insertText;
  final String description;
}

const List<CssColorFunction> cssColorFunctions = <CssColorFunction>[
${colorFunctions
  .map(
    (f) =>
      `  CssColorFunction(label: ${dartString(f.label)}, func: ${dartString(
        f.func
      )}, insertText: ${dartString(f.insertText)}, description: ${dartString(
        f.desc
      )}),`
  )
  .join('\n')}
];

/// Color keywords (upstream \`languageFacts.colorKeywords\`).
const Map<String, String> cssColorKeywords = <String, String>{
${renderMap(colorKeywords)}
};

/// Named colors in upstream provider order (completion order depends on it);
/// the value description is the upstream hex string.
const List<CssValueData> cssNamedColorEntries = <CssValueData>[
${colors
  .map(
    ([name, hex]) =>
      `  CssValueData(name: ${dartString(name)}, description: ${dartString(
        hex
      )}),`
  )
  .join('\n')}
];

/// HTML5 element names offered by selector completion.
const List<String> cssHtml5Tags = ${dartList(builtin.html5Tags)};

/// SVG element names offered by selector completion.
const List<String> cssSvgElements = ${dartList(builtin.svgElements)};

/// Page box directives (\`@top-left\` etc.) known upstream.
const List<String> cssPageBoxDirectives = ${dartList(builtin.pageBoxDirectives)};
`;

fs.writeFileSync(outFile, content);
console.log(
  `wrote ${outFile} (${props.length} properties, ${atDirectives.length} at-rules, ` +
    `${pseudoClasses.length} pseudo-classes, ${pseudoElements.length} pseudo-elements)`
);
