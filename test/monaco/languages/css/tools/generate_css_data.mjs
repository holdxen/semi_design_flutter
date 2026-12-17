#!/usr/bin/env node
// Generates lib/src/monaco/languages/css/css_data.dart from the upstream
// CSS data + color tables shipped with vscode-css-languageservice (the same
// package Monaco 0.57's CSS worker uses).
//
// Usage:
//   node test/monaco/languages/css/tools/generate_css_data.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../generate_css_data.mjs
//
// The generated file is committed; Dart tests never run Node.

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
const dataPkg = require('vscode-css-languageservice/package.json');
const cssData = require('vscode-css-languageservice/lib/umd/data/webCustomData.js').cssData;
const colorsModule = require('vscode-css-languageservice/lib/umd/languageFacts/colors.js');

const checkoutPkg = require(path.join(checkout, 'package.json'));
const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(here, '..', '..', '..', '..', '..', 'lib', 'src', 'monaco', 'languages', 'css', 'css_data.dart');

const props = (cssData.properties || []).map((p) => p.name).sort();
const atRules = (cssData.atDirectives || []).map((p) => p.name).sort();
const pseudoClasses = (cssData.pseudoClasses || []).map((p) => p.name).sort();
const pseudoElements = (cssData.pseudoElements || []).map((p) => p.name).sort();
// Vendor-prefixed duplicates are intentionally kept: upstream's data provider
// registers all names and property lookup is case-insensitive.
const colors = Object.entries(colorsModule.colors)
  .sort(([a], [b]) => a.localeCompare(b))
  .map(([name, hex]) => [name, hex]);

function dartString(s) {
  return `'${s.replaceAll('\\', '\\\\').replaceAll("'", "\\'")}'`;
}
function wrapList(items, indent = '  ') {
  const lines = [];
  let current = indent;
  for (const item of items) {
    const piece = `${dartString(item)}, `;
    if (current.length + piece.length > 80 && current.trim().length > 0) {
      lines.push(current.trimEnd());
      current = indent;
    }
    current += piece;
  }
  if (current.trim().length > 0) lines.push(current.trimEnd());
  return lines.join('\n');
}
function dartMap(entries, indent = '  ') {
  const lines = [];
  for (const [k, v] of entries) {
    lines.push(`${indent}${dartString(k)}: ${dartString(v)},`);
  }
  return lines.join('\n');
}

const content = `// GENERATED FILE — do not edit by hand.
//
// Regenerate with:
//   node test/monaco/languages/css/tools/generate_css_data.mjs
//
// Source: vscode-css-languageservice@${dataPkg.version} (shipped in the local
// monaco-editor ${checkoutPkg.version} checkout), which is what Monaco's CSS
// worker uses. The package is MIT licensed:
//
//   Copyright (c) Microsoft Corporation. All rights reserved.
//   Licensed under the MIT License.
//
// Extracted data:
//   * CSS property names (${props.length}), at-rule names (${atRules.length}),
//     pseudo-class names (${pseudoClasses.length}) and pseudo-element names
//     (${pseudoElements.length}) from the default \`webCustomData\` provider.
//   * Named CSS colors (${colors.length}) from \`languageFacts/colors.js\`.
//
// Only the names are kept here (no descriptions/browser support), matching what
// validation needs (unknown property / unknown at-rule) and document colors
// (named colors). Completion/hover documentation needs the full provider data,
// generated separately into css_completion_data.dart by
// generate_css_completion_data.mjs.

/// Standard + vendor CSS property names known to the default upstream data
/// provider. Lowercase; lookup is case-insensitive upstream.
const List<String> cssKnownPropertyNames = <String>[
${wrapList(props)}
];

/// At-rule names known to the default upstream data provider, including the
/// leading \`@\`.
const List<String> cssKnownAtRuleNames = <String>[
${wrapList(atRules)}
];

/// Pseudo-class names known to the default upstream data provider.
const List<String> cssKnownPseudoClassNames = <String>[
${wrapList(pseudoClasses)}
];

/// Pseudo-element names known to the default upstream data provider.
const List<String> cssKnownPseudoElementNames = <String>[
${wrapList(pseudoElements)}
];

/// CSS named colors: lowercase name -> \`#rrggbb\`.
const Map<String, String> cssNamedColors = <String, String>{
${dartMap(colors)}
};
`;

fs.writeFileSync(outFile, content);
console.log(`wrote ${outFile} (${props.length} properties, ${atRules.length} at-rules, ${colors.length} colors)`);
