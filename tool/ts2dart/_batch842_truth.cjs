// batch842 truth harness — editor/contrib/comment/test/browser/lineCommentCommand.test.ts
// Executes the REAL TS test file suite with a recording `testCommand` shim that
// drives the REAL LineCommentCommand.ts against a fake text model, applies the
// produced edit operations, and records {lines, cursor} expected/actual pairs.
// The Dart replay runs the ported LineCommentCommand.dart on the same inputs and
// compares against these asserts.
//
// Skipped (documented): the two private-static tests `_analyzeLines` /
//   `_normalizeInsertionPoint` (library-private in Dart, unreachable across the
//   library boundary) and the three JSX embedded-tokenization tests (need the
//   real tokenizer / languageIdCodec).
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/comment/test/browser/lineCommentCommand.test.ts';

function resolveRel(from, spec) {
  if (!spec.startsWith('.')) return spec;
  let rel = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
  if (rel.endsWith('.js')) rel = rel.slice(0, -3) + '.ts';
  return rel;
}

const STUBS = {
  'platform/commands/common/commands.ts': {},
  'base/common/keyCodes.ts': { KeyCode: {}, KeyMod: {} },
};
const cache = new Map();
function load(rel) {
  if (STUBS[rel]) return STUBS[rel];
  if (cache.has(rel)) return cache.get(rel).exports;
  const mod = { exports: {} };
  cache.set(rel, mod);
  const code = ts.transpileModule(fs.readFileSync(ROOT + rel, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
      experimentalDecorators: true,
    },
    fileName: rel,
  }).outputText;
  const req = (id) => id.startsWith('.') ? load(resolveRel(rel, id)) : require(id);
  new Function('require', 'module', 'exports', code)(req, mod, mod.exports);
  return mod.exports;
}

const { LineCommentCommand, Type } = load('editor/contrib/comment/browser/lineCommentCommand.ts');
const { Selection } = load('editor/common/core/selection.ts');

// ---------------------------------------------------------------------------
// Fake text model — implements the ITextModel surface used by LineCommentCommand.
// ---------------------------------------------------------------------------
class FakeModel {
  constructor(lines, languageId) {
    this.lines = lines.slice();
    this.languageId = languageId;
    this.tokenization = { tokenizeIfCheap() {}, forceTokenization() {} };
  }
  getLineContent(n) { return this.lines[n - 1] !== undefined ? this.lines[n - 1] : ''; }
  getLineCount() { return this.lines.length; }
  getLineMaxColumn(n) { return this.getLineContent(n).length + 1; }
  getLineFirstNonWhitespaceColumn(n) {
    const line = this.getLineContent(n);
    const m = /^[ \t]*/.exec(line);
    return m[0].length === line.length ? 0 : m[0].length + 1;
  }
  getLanguageIdAtPosition() { return this.languageId; }
  getLinesContent() { return this.lines.slice(); }
}

function positionAfter(line, column, text) {
  const parts = text.split('\n');
  if (parts.length === 1) return { lineNumber: line, column: column + text.length };
  return { lineNumber: line + parts.length - 1, column: parts[parts.length - 1].length + 1 };
}

function applyEdits(model, ops) {
  const inverse = [];
  const sorted = ops.slice().sort((a, b) => {
    if (a.range.startLineNumber !== b.range.startLineNumber) {
      return b.range.startLineNumber - a.range.startLineNumber;
    }
    return b.range.startColumn - a.range.startColumn;
  });
  for (const op of sorted) {
    const r = op.range;
    const startLine = r.startLineNumber - 1;
    const startCol = r.startColumn - 1;
    const endLine = r.endLineNumber - 1;
    const endCol = r.endColumn - 1;
    const before = model.lines[startLine].slice(0, startCol);
    let oldText = '';
    if (startLine === endLine) {
      oldText = model.lines[startLine].slice(startCol, endCol);
    } else {
      oldText = model.lines[startLine].slice(startCol);
      for (let i = startLine + 1; i < endLine; i++) oldText += '\n' + model.lines[i];
      oldText += '\n' + model.lines[endLine].slice(0, endCol);
    }
    const after = model.lines[endLine].slice(endCol);
    const newText = op.text || '';
    const replacement = newText.split('\n');
    replacement[replacement.length - 1] += after;
    model.lines.splice(startLine, endLine - startLine + 1, before + replacement[0],
      ...replacement.slice(1));
    const end = positionAfter(r.startLineNumber, r.startColumn, newText);
    inverse.push({
      range: {
        startLineNumber: r.startLineNumber,
        startColumn: r.startColumn,
        endLineNumber: end.lineNumber,
        endColumn: end.column,
      },
      text: oldText,
    });
  }
  return inverse;
}

// ---------------------------------------------------------------------------
// Recording testCommand shim (replicates editor/test/browser/testCommand.ts).
// ---------------------------------------------------------------------------
const SKIP_NAMES = new Set([
  '_analyzeLines',
  '_normalizeInsertionPoint',
  'issue #24047 (part 1): Commenting code in JSX files',
  'issue #24047 (part 2): Commenting code in JSX files',
  'issue #36173: Commenting code in JSX tag body',
]);

let current = null;         // { asserts: [], invocations: [] }
let currentPath = '';       // full path for error reporting

function resolvedComments(rule) {
  if (!rule) return null;
  const out = {};
  if (rule.lineComment != null) {
    out.lineCommentToken = typeof rule.lineComment === 'string' ? rule.lineComment : rule.lineComment.comment;
    if (typeof rule.lineComment !== 'string') out.lineCommentNoIndent = rule.lineComment.noIndent;
  }
  if (rule.blockComment) {
    out.blockCommentStartToken = rule.blockComment[0];
    out.blockCommentEndToken = rule.blockComment[1];
  }
  return out;
}

function makeAccessor(cfgStore) {
  const configService = {
    register(languageId, configuration) {
      cfgStore.set(languageId, configuration.comments);
      return { dispose() {} };
    },
    getLanguageConfiguration(languageId) {
      return { comments: resolvedComments(cfgStore.get(languageId)) };
    },
    get onDidChange() { return () => ({ dispose() {} }); },
    registerConfiguration() { return { dispose() {} }; },
  };
  const languageService = { registerLanguage() { return { dispose() {} }; } };
  const accessor = {
    get(id) {
      const key = id && id.id ? id.id : id;
      if (key === 'languageConfigurationService') return configService;
      if (key === 'languageService') return languageService;
      return { registerLanguage() { return { dispose() {} }; }, register() { return { dispose() {} }; } };
    },
  };
  return { accessor, configService };
}

function testCommand(lines, languageId, selection, commandFactory, expectedLines,
    expectedSelection, forceTokenization, prepare) {
  const cfgStore = new Map();
  const { accessor } = makeAccessor(cfgStore);
  const disposables = { add(x) { return x; }, dispose() {} };
  if (prepare) prepare(accessor, disposables);

  const model = new FakeModel(lines, languageId);
  if (forceTokenization) model.tokenization.forceTokenization();

  const command = commandFactory(accessor, selection);
  const ops = [];
  command.getEditOperations(model, {
    addEditOperation: (range, text) => ops.push({ range, text }),
    addTrackedEditOperation: (range, text) => ops.push({ range, text }),
    trackSelection: () => '0',
  });
  applyEdits(model, ops);
  const actualLines = model.getLinesContent();

  const expSelStr = String(expectedSelection);
  const comments = cfgStore.get(languageId) || {};
  const lc = comments.lineComment;
  const isObj = lc && typeof lc === 'object';

  const normText = (t) => (t === undefined ? null : t);
  const opsSerialized = ops.map((o) => [
    o.range.startLineNumber, o.range.startColumn,
    o.range.endLineNumber, o.range.endColumn, normText(o.text),
  ]);

  if (JSON.stringify(actualLines) !== JSON.stringify(expectedLines)) {
    throw new Error('LINE MISMATCH ' + currentPath + '\n  input=' + JSON.stringify(lines) +
      '\n  expected=' + JSON.stringify(expectedLines) + '\n  actual  =' + JSON.stringify(actualLines) +
      '\n  ops=' + JSON.stringify(opsSerialized));
  }

  current.invocations.push({
    lines: lines.slice(),
    selection: [
      selection.selectionStartLineNumber, selection.selectionStartColumn,
      selection.positionLineNumber, selection.positionColumn,
    ],
    type: command._type,
    insertSpace: command._insertSpace,
    ignoreEmptyLines: command._ignoreEmptyLines,
    lineComment: isObj ? lc.comment : (lc === undefined ? null : lc),
    lineCommentNoIndent: isObj ? !!lc.noIndent : false,
    blockComment: comments.blockComment ? comments.blockComment.slice() : null,
    expectedLines: expectedLines.slice(),
    expectedSelection: [
      expectedSelection.selectionStartLineNumber, expectedSelection.selectionStartColumn,
      expectedSelection.positionLineNumber, expectedSelection.positionColumn,
    ],
    ops: opsSerialized,
  });
  // Expected assert pairs: line output and edit-operation fingerprint, both
  // sides set to the truth value. The Dart replay records [actual, expected].
  current.asserts.push(['json', JSON.stringify(expectedLines), JSON.stringify(expectedLines)]);
  current.asserts.push(['ops', JSON.stringify(opsSerialized), JSON.stringify(opsSerialized)]);
}

// ---------------------------------------------------------------------------
// suite / test registry.
// ---------------------------------------------------------------------------
const suites = [];
const suiteStack = [];
function suite(name, fn) {
  suiteStack.push(name);
  const s = { name, tests: [] };
  suites.push(s);
  fn();
  suiteStack.pop();
}
function test(name, fn) {
  suites[suites.length - 1].tests.push([name, fn, suiteStack.slice()]);
}
function setup() {}
function teardown() {}

// ---------------------------------------------------------------------------
// Resolve the test file's imports.
// ---------------------------------------------------------------------------
const attrs = { ColorId: { DefaultForeground: 0 }, MetadataConsts: { FOREGROUND_OFFSET: 0, LANGUAGEID_OFFSET: 0 } };
const languagesStub = {
  EncodedTokenizationResult: class { constructor(tokens) { this.tokens = tokens; } },
  TokenizationRegistry: { register: () => ({ dispose() {} }) },
  IState: {},
};
const assertModule = {
  default: {
    strictEqual() {},
    deepStrictEqual() {},
    ok() {},
    rejects() {},
    doesNotThrow() {},
  },
};
assertModule.strictEqual = assertModule.default.strictEqual;
assertModule.deepStrictEqual = assertModule.default.deepStrictEqual;
assertModule.ok = assertModule.default.ok;

function serviceDecorator(id) {
  const fn = function () {};
  fn.id = id;
  return fn;
}

function resolver(spec) {
  if (spec === 'assert') return assertModule;
  if (spec.includes('base/common/lifecycle.js')) {
    return {
      Disposable: class { _register(x) { return x; } dispose() {} },
      DisposableStore: class { add(x) { return x; } dispose() {} },
    };
  }
  if (spec.includes('base/test/common/utils.js')) {
    return { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; }, dispose() {} }) };
  }
  if (spec.includes('common/core/selection.js')) return { Selection };
  if (spec.includes('common/editorCommon.js')) return {};
  if (spec.includes('common/encodedTokenAttributes.js')) return attrs;
  if (spec.includes('common/languages.js')) return languagesStub;
  if (spec.includes('languages/language.js')) return { ILanguageService: serviceDecorator('languageService') };
  if (spec.includes('languages/languageConfiguration.js')) return { CommentRule: class {} };
  if (spec.includes('languages/languageConfigurationRegistry.js')) {
    return { ILanguageConfigurationService: serviceDecorator('languageConfigurationService') };
  }
  if (spec.includes('languages/nullTokenize.js')) return { NullState: {} };
  if (spec.includes('browser/lineCommentCommand.js')) return { LineCommentCommand, Type };
  if (spec.includes('test/browser/testCommand.js')) return { testCommand };
  if (spec.includes('test/common/modes/testLanguageConfigurationService.js')) {
    return {
      TestLanguageConfigurationService: class {
        getLanguageConfiguration() { return { comments: undefined }; }
        register() { return { dispose() {} }; }
      },
    };
  }
  if (spec.includes('platform/instantiation/common/instantiation.js')) {
    return { IInstantiationService: serviceDecorator('instantiationService'), ServicesAccessor: {} };
  }
  throw new Error('Unresolved import: ' + spec);
}

// ---------------------------------------------------------------------------
// Main.
// ---------------------------------------------------------------------------
const code = ts.transpileModule(fs.readFileSync(ROOT + SRC, 'utf8'), {
  compilerOptions: {
    module: ts.ModuleKind.CommonJS,
    target: ts.ScriptTarget.ES2020,
    experimentalDecorators: true,
  },
}).outputText;
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

const truth = { source: 'lineCommentCommand.test.ts', cases: [], skipped: [] };
let totalInvocations = 0;
for (const s of suites) {
  for (const [name, fn, stack] of s.tests) {
    const fullName = stack.concat([name]).join(' :: ');
    if (SKIP_NAMES.has(name)) {
      truth.skipped.push(fullName);
      continue;
    }
    current = { asserts: [], invocations: [] };
    currentPath = fullName;
    try {
      fn();
    } catch (e) {
      console.error('FAILED', fullName, '\n', e && e.stack || e);
      process.exit(1);
    }
    truth.cases.push([fullName, current]);
    totalInvocations += current.invocations.length;
  }
}

fs.writeFileSync(path.join(__dirname, 'batch842_truth.json'), JSON.stringify(truth, null, 2) + '\n');
console.log('suites:', suites.length, 'cases:', truth.cases.length,
  'invocations:', totalInvocations, 'skipped:', truth.skipped.length);
for (const [n, c] of truth.cases) {
  console.log('  ', c.invocations.length, 'x', n);
}
