#!/usr/bin/env node
// Generates lib/src/monaco/languages/css/css_scss_less_completion_data.dart
// from the SCSS/LESS completion tables shipped with
// vscode-css-languageservice@6.2.14 (the package Monaco 0.57's CSS worker
// uses for languageId `scss` / `less`):
//
//   * lib/umd/services/scssCompletion.js  SCSSCompletion (builtInFuncs,
//     colorProposals, selectorFuncs, variableDefaults, scssAtDirectives,
//     scssModuleLoaders, scssModuleBuiltIns);
//   * lib/umd/services/lessCompletion.js  LESSCompletion (builtInProposals,
//     colorProposals).
//
// The generated file is committed; Dart tests never run Node. Order is kept
// exactly (completion item order depends on it). Module documentation is
// pre-merged the way upstream `addReferencesToDocumentation` does it
// (markdown value + blank line + `[name](url) | ...`).
//
// Usage:
//   node test/monaco/languages/css/tools/generate_css_scss_less_data.mjs
//   MONACO_CHECKOUT=/path/to/monaco-editor node .../generate_css_scss_less_data.mjs

import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';

const checkout =
  process.env.MONACO_CHECKOUT ||
  path.join(os.homedir(), 'Documents/Code/Html/monaco-editor');
const require = createRequire(path.join(checkout, 'package.json'));
const scss = require('vscode-css-languageservice/lib/umd/services/scssCompletion.js').SCSSCompletion;
const less = require('vscode-css-languageservice/lib/umd/services/lessCompletion.js').LESSCompletion;
const dataPkg = require('vscode-css-languageservice/package.json');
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
  'css_scss_less_completion_data.dart'
);

function dartString(s) {
  // JSON escaping produces a valid Dart double-quoted literal; `$` must be
  // escaped because it starts Dart string interpolation.
  return JSON.stringify(String(s)).replaceAll('$', '\\$');
}

function markdownDocWithReferences(item) {
  let value = item.documentation;
  if (item.references && item.references.length > 0) {
    value += '\n\n';
    value += item.references.map((r) => `[${r.name}](${r.url})`).join(' | ');
  }
  return value;
}

function renderScssFunction(f) {
  const parts = [`func: ${dartString(f.func)}`];
  if (f.desc !== undefined) parts.push(`description: ${dartString(f.desc)}`);
  if (f.type !== undefined) parts.push(`type: ${dartString(f.type)}`);
  return `CssScssFunctionProposal(${parts.join(', ')})`;
}

function renderLessFunction(f) {
  const parts = [`name: ${dartString(f.name)}`];
  if (f.example !== undefined) parts.push(`example: ${dartString(f.example)}`);
  if (f.description !== undefined) {
    parts.push(`description: ${dartString(f.description)}`);
  }
  if (f.type !== undefined) parts.push(`type: ${dartString(f.type)}`);
  return `CssLessFunctionProposal(${parts.join(', ')})`;
}

function renderAtDirective(a) {
  const parts = [
    `label: ${dartString(a.label)}`,
    `documentation: ${dartString(a.documentation)}`,
  ];
  if (a.insertText !== undefined) {
    parts.push(`insertText: ${dartString(a.insertText)}`);
    parts.push(`isSnippet: true`);
  }
  return `CssScssAtDirective(${parts.join(', ')})`;
}

function renderModule(item) {
  const parts = [
    `label: ${dartString(item.label)}`,
    `documentation: ${dartString(markdownDocWithReferences(item))}`,
  ];
  if (item.insertText !== undefined) {
    parts.push(`insertText: ${dartString(item.insertText)}`);
    parts.push(`isSnippet: true`);
  }
  return `CssScssModule(${parts.join(', ')})`;
}

const scssBuiltIns = scss.builtInFuncs.map(renderScssFunction);
const scssColors = scss.colorProposals.map(renderScssFunction);
const scssSelectors = scss.selectorFuncs.map(renderScssFunction);
const scssAt = scss.scssAtDirectives.map(renderAtDirective);
const scssLoaders = scss.scssModuleLoaders.map(renderModule);
const scssModules = scss.scssModuleBuiltIns.map(renderModule);
const lessBuiltIns = less.builtInProposals.map(renderLessFunction);
const lessColors = less.colorProposals.map(renderLessFunction);

const defaults = Object.entries(scss.variableDefaults)
  .map(([key, value]) => `  ${dartString(key)}: ${dartString(value)},`)
  .join('\n');

const content = `// GENERATED FILE — do not edit by hand.
//
// SCSS/LESS completion tables of vscode-css-languageservice@${dataPkg.version}
// (from monaco-editor ${checkoutPkg.version} node_modules), extracted from:
//   * services/scssCompletion.js  SCSSCompletion.builtInFuncs,
//     colorProposals, selectorFuncs, variableDefaults, scssAtDirectives,
//     scssModuleLoaders, scssModuleBuiltIns;
//   * services/lessCompletion.js  LESSCompletion.builtInProposals,
//     colorProposals.
// Regenerate with
//   node test/monaco/languages/css/tools/generate_css_scss_less_data.mjs
//
// Module documentation has upstream \`addReferencesToDocumentation\`
// pre-applied (markdown + blank line + \`[Sass documentation](url)\`).

/// One SCSS function proposal: raw upstream \`func\` signature, plain-string
/// documentation (\`desc\`) and the optional restriction \`type\` used to filter
/// term proposals against a property entry's restrictions.
class CssScssFunctionProposal {
  const CssScssFunctionProposal({
    required this.func,
    this.description,
    this.type,
  });

  final String func;
  final String? description;
  final String? type;
}

/// One LESS function proposal (upstream \`{name, example, description, type?}\`).
class CssLessFunctionProposal {
  const CssLessFunctionProposal({
    required this.name,
    this.example,
    this.description,
    this.type,
  });

  final String name;
  final String? example;
  final String? description;
  final String? type;
}

/// One SCSS at-directive completion (\`scssAtDirectives\`): plain-string
/// documentation, no textEdit upstream, optional snippet insertText.
class CssScssAtDirective {
  const CssScssAtDirective({
    required this.label,
    required this.documentation,
    this.insertText,
    this.isSnippet = false,
  });

  final String label;
  final String documentation;
  final String? insertText;
  final bool isSnippet;
}

/// One SCSS module completion (\`scssModuleLoaders\` / \`scssModuleBuiltIns\`):
/// markdown documentation already merged with its references, optional
/// snippet insertText (\`@use $0;\` / \`@forward $0;\`).
class CssScssModule {
  const CssScssModule({
    required this.label,
    required this.documentation,
    this.insertText,
    this.isSnippet = false,
  });

  final String label;
  final String documentation;
  final String? insertText;
  final bool isSnippet;
}

/// SCSS \`getTermProposals\` built-in functions in upstream order.
const List<CssScssFunctionProposal> cssScssBuiltInFunctions = <CssScssFunctionProposal>[
${scssBuiltIns.map((s) => '  ' + s + ',').join('\n')}
];

/// SCSS \`getColorProposals\` color functions (prepended to the base CSS color
/// proposals when the property has a \`color\` restriction).
const List<CssScssFunctionProposal> cssScssColorProposals = <CssScssFunctionProposal>[
${scssColors.map((s) => '  ' + s + ',').join('\n')}
];

/// SCSS \`getCompletionsForSelector\` selector functions (sortText \`z\`).
const List<CssScssFunctionProposal> cssScssSelectorFunctions = <CssScssFunctionProposal>[
${scssSelectors.map((s) => '  ' + s + ',').join('\n')}
];

/// SCSS \`scssAtDirectives\` (\`getCompletionsForDeclarationProperty\` and
/// \`getCompletionForTopLevel\`).
const List<CssScssAtDirective> cssScssAtDirectives = <CssScssAtDirective>[
${scssAt.map((s) => '  ' + s + ',').join('\n')}
];

/// SCSS \`scssModuleLoaders\` (\`getCompletionForTopLevel\`).
const List<CssScssModule> cssScssModuleLoaders = <CssScssModule>[
${scssLoaders.map((s) => '  ' + s + ',').join('\n')}
];

/// SCSS \`scssModuleBuiltIns\` (\`getCompletionForImportPath\` for \`@use\` /
/// \`@forward\` string literals).
const List<CssScssModule> cssScssModuleBuiltIns = <CssScssModule>[
${scssModules.map((s) => '  ' + s + ',').join('\n')}
];

/// SCSS \`SCSSCompletion.variableDefaults\` used by \`createReplaceFunction\`
/// to fill snippet tab stops for \`$name\` parameters.
const Map<String, String> cssScssVariableDefaults = <String, String>{
${defaults}
};

/// LESS \`getTermProposals\` built-in functions in upstream order.
const List<CssLessFunctionProposal> cssLessBuiltInFunctions = <CssLessFunctionProposal>[
${lessBuiltIns.map((s) => '  ' + s + ',').join('\n')}
];

/// LESS \`getColorProposals\` color functions (prepended to the base CSS color
/// proposals when the property has a \`color\` restriction).
const List<CssLessFunctionProposal> cssLessColorProposals = <CssLessFunctionProposal>[
${lessColors.map((s) => '  ' + s + ',').join('\n')}
];
`;

fs.writeFileSync(outFile, content);
console.log(
  `wrote ${outFile} (${scssBuiltIns.length} SCSS builtins, ${scssColors.length} SCSS colors, ` +
    `${scssSelectors.length} SCSS selectors, ${scssAt.length} SCSS at-directives, ` +
    `${lessBuiltIns.length} LESS builtins, ${lessColors.length} LESS colors)`
);
