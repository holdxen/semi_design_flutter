/**
 * Captures the token stream of the **real upstream TextMate runtime**
 * (`vscode-textmate` 9.4.0, the version the Dart port declares) over the
 * upstream repository's own tokenization corpus.
 *
 * This is the oracle for `test/monaco/textmate/tokenize_replay_test.dart`; no
 * expectation in `tokenize_golden.json` comes from the Dart implementation.
 *
 * Usage, from the repository root (Node >= 18):
 *
 *   # one-time: install the oracle exactly at the ported version
 *   npm install --prefix /tmp/textmate-oracle vscode-textmate@9.4.0
 *
 *   # regenerate tokenize_golden.json from the vendored fixtures
 *   node test/monaco/textmate/reference/capture_upstream_textmate.mjs
 *
 *   # check that the committed golden still equals a fresh oracle run
 *   node test/monaco/textmate/reference/capture_upstream_textmate.mjs --verify
 *
 * Optional environment / flags:
 *   VSCODE_TEXTMATE_ORACLE=/tmp/textmate-oracle   where vscode-textmate is installed
 *   TEXTMATE_UPSTREAM_ROOT=/tmp/ref-vscode-textmate  use an upstream checkout's
 *                                                   test-cases/ instead of the vendored copy
 *   --fixtures <dir>   directory containing `test-cases/` (default: vendored copy)
 *   --out <file>       golden path (default: tokenize_golden.json next to this script)
 *   --verify           compare against --out instead of writing it
 *
 * What it does, mirroring `src/tests/tokenization.test.ts` at commit
 * `faa1ee7be53fde034b8154f3f4269da2af3bc06a`:
 *   1. reads every case of `test-cases/first-mate/tests.json` and
 *      `test-cases/suite1/tests.json` and `test-cases/suite1/whileTests.json`
 *      (95 cases in this upstream revision);
 *   2. parses each case's declared grammar files with the oracle's
 *      `parseRawGrammar`, registering them by scope name;
 *   3. builds a `Registry` whose `loadGrammar` returns those raw grammars and
 *      whose `getInjections` returns the case's `grammarInjections`;
 *   4. tokenizes each line in order, carrying the `ruleStack` between lines, and
 *      records per-line `{s, e, sc}` tokens (start/end UTF-16 indices and
 *      scopes) exactly as the runtime produced them;
 *   5. also records the upstream test file's own expectation (`expected`) so the
 *      two independent references can be cross-checked.
 *
 * The oracle runs the published `vscode-textmate@9.4.0` WebAssembly build
 * (`vscode-textmate/wasm`), whose Oniguruma regex engine ships inside
 * `release/wasm/vscode-textmate.wasm`.
 */

import * as crypto from 'node:crypto';
import * as fs from 'node:fs';
import * as path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_FIXTURES = HERE;
const DEFAULT_OUT = path.join(HERE, '..', 'tokenize_golden.json');

function arg(name, fallback) {
  const index = process.argv.indexOf(name);
  return index >= 0 && index + 1 < process.argv.length
    ? process.argv[index + 1]
    : fallback;
}

const FIXTURES = arg('--fixtures', process.env.TEXTMATE_UPSTREAM_ROOT ?? DEFAULT_FIXTURES);
const OUT = arg('--out', DEFAULT_OUT);
const VERIFY = process.argv.includes('--verify');

const ORACLE_ROOT =
  process.env.VSCODE_TEXTMATE_ORACLE ?? '/tmp/textmate-oracle';

const suites = [
  'test-cases/first-mate/tests.json',
  'test-cases/suite1/tests.json',
  'test-cases/suite1/whileTests.json',
];

// ---------------------------------------------------------------------------
// Oracle loading
// ---------------------------------------------------------------------------

const pkgPath = path.join(ORACLE_ROOT, 'node_modules/vscode-textmate/package.json');
if (!fs.existsSync(pkgPath)) {
  throw new Error(
    `vscode-textmate is not installed at ${ORACLE_ROOT}.\n` +
      'Run: npm install --prefix /tmp/textmate-oracle vscode-textmate@9.4.0',
  );
}
const oracleVersion = JSON.parse(fs.readFileSync(pkgPath, 'utf8')).version;
const wasmMain = path.join(ORACLE_ROOT, 'node_modules/vscode-textmate/release/wasm/main.js');
const wasmBytes = fs.readFileSync(
  path.join(ORACLE_ROOT, 'node_modules/vscode-textmate/release/wasm/vscode-textmate.wasm'),
);
const { loadWASM } = await import(pathToFileURL(wasmMain).href);
const textmate = await loadWASM({ data: new Uint8Array(wasmBytes) });

// ---------------------------------------------------------------------------
// Corpus capture
// ---------------------------------------------------------------------------

function sha256(file) {
  return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

/**
 * The `scopeName` a raw grammar declares.
 *
 * The WebAssembly build returns opaque raw grammars ("its contents can't be
 * read"), so the scope name is read from the file instead: top-level JSON key
 * for `.json`, the plist string following the `scopeName` key otherwise.
 */
function rawScopeName(content, filePath) {
  if (filePath.endsWith('.json')) {
    const parsed = JSON.parse(content);
    if (typeof parsed.scopeName === 'string') return parsed.scopeName;
    throw new Error(`grammar has no scopeName: ${filePath}`);
  }
  const match = content.match(
    /<key>\s*scopeName\s*<\/key>\s*<string>([^<]*)<\/string>/,
  );
  if (match) return match[1].trim();
  throw new Error(`grammar has no scopeName: ${filePath}`);
}

const cases = [];

for (const suite of suites) {
  const suitePath = path.join(FIXTURES, suite);
  if (!fs.existsSync(suitePath)) {
    throw new Error(`missing upstream test file: ${suitePath}`);
  }
  const tests = JSON.parse(fs.readFileSync(suitePath, 'utf8'));
  const suiteDir = path.dirname(suitePath);

  for (let index = 0; index < tests.length; index++) {
    const test = tests[index];
    const record = {
      source: suite,
      index,
      desc: test.desc,
      // `grammarPath` is optional upstream: tests that only declare
      // `grammarScopeName` + `grammars` are anchored on their first grammar
      // file. The golden records that anchor so the Dart replay can load the
      // same set of grammar files.
      entry: test.grammarPath ?? test.grammars?.[0] ?? null,
      entryScope: test.grammarScopeName ?? null,
      injections: test.grammarInjections ?? null,
      grammarFiles: test.grammars,
      lines: test.lines.map((line) => line.line),
      tokens: [],
      expected: test.lines.map((line) => line.tokens),
      error: null,
    };

    try {
      // Mirror `performTest` of the upstream harness: parse every declared
      // grammar, keyed by the scope name the raw grammar itself declares.
      const grammarByScope = {};
      for (const grammarPath of test.grammars) {
        const content = fs.readFileSync(path.join(suiteDir, grammarPath)).toString();
        const rawGrammar = textmate.parseRawGrammar(content, grammarPath);
        const scopeName = rawScopeName(content, grammarPath);
        grammarByScope[scopeName] = rawGrammar;
        if (!record.entryScope && grammarPath === test.grammarPath) {
          record.entryScope = scopeName;
        }
      }
      if (!record.entryScope) {
        throw new Error('I HAVE NO GRAMMAR FOR TEST');
      }

      const registry = new textmate.Registry({
        loadGrammar: (scopeName) => Promise.resolve(grammarByScope[scopeName]),
        getInjections: (scopeName) =>
          scopeName === record.entryScope ? test.grammarInjections : undefined,
      });

      const grammar = await registry.loadGrammar(record.entryScope);
      if (!grammar) {
        throw new Error('I HAVE NO GRAMMAR FOR TEST');
      }

      let state = null;
      for (const testLine of test.lines) {
        const result = grammar.tokenizeLine(testLine.line, state);
        record.tokens.push(
          result.tokens.map((token) => ({
            s: token.startIndex,
            e: token.endIndex,
            sc: token.scopes,
          })),
        );
        state = result.ruleStack;
      }
      grammar.dispose();
      registry.dispose();
    } catch (error) {
      record.error = String(error);
    }

    cases.push(record);
  }
}

// ---------------------------------------------------------------------------
// Provenance metadata
// ---------------------------------------------------------------------------

const fixtureFiles = [];
for (const suite of suites) {
  const suitePath = path.join(FIXTURES, suite);
  fixtureFiles.push([suite, sha256(suitePath)]);
  const suiteDir = path.dirname(suitePath);
  for (const entry of fs.readdirSync(suiteDir, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue;
    for (const name of fs.readdirSync(path.join(suiteDir, entry.name)).sort()) {
      const rel = path.posix.join(path.posix.dirname(suite), entry.name, name);
      fixtureFiles.push([rel, sha256(path.join(suiteDir, entry.name, name))]);
    }
  }
}
fixtureFiles.sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0));
const fixturesHash = crypto
  .createHash('sha256')
  .update(fixtureFiles.map(([name, hash]) => `${hash}  ${name}`).join('\n'))
  .digest('hex');

const meta = {
  oracle: {
    package: 'vscode-textmate',
    version: oracleVersion,
    entry: 'vscode-textmate/wasm (release/wasm/vscode-textmate.wasm)',
    upstreamRepo: 'https://github.com/microsoft/vscode-textmate',
    upstreamCommit: 'faa1ee7be53fde034b8154f3f4269da2af3bc06a',
    upstreamVersion: '9.4.0',
  },
  corpus: {
    suites,
    cases: cases.length,
    fixturesHash,
    fixtures: fixtureFiles.length,
  },
  capturedAt: new Date().toISOString(),
};

// ---------------------------------------------------------------------------
// Write / verify
// ---------------------------------------------------------------------------

const serialized = JSON.stringify(cases);

if (VERIFY) {
  const committed = fs.existsSync(OUT) ? fs.readFileSync(OUT, 'utf8') : null;
  if (committed === null) {
    console.error(`missing golden: ${OUT}`);
    process.exit(1);
  }
  if (committed === serialized) {
    console.log(
      `OK: ${cases.length} cases from ${suites.join(', ')} match vscode-textmate@${oracleVersion}`,
    );
    console.log(`oracle upstream commit faa1ee7be53fde034b8154f3f4269da2af3bc06a`);
    console.log(`fixturesHash ${fixturesHash}`);
    process.exit(0);
  }
  const committedCases = JSON.parse(committed);
  for (let i = 0; i < Math.max(committedCases.length, cases.length); i++) {
    const a = JSON.stringify(committedCases[i]);
    const b = JSON.stringify(cases[i]);
    if (a !== b) {
      console.error(`first difference at case ${i}:`);
      console.error(`  golden : ${String(a).slice(0, 2000)}`);
      console.error(`  oracle : ${String(b).slice(0, 2000)}`);
      break;
    }
  }
  process.exit(1);
}

fs.writeFileSync(OUT, serialized);
fs.writeFileSync(path.join(HERE, 'oracle_meta.json'), JSON.stringify(meta, null, 2) + '\n');
console.log(
  `wrote ${cases.length} cases to ${OUT} from vscode-textmate@${oracleVersion} (${suites.length} suites)`,
);
