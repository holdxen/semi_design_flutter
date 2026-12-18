// 用上游（VS Code HEAD / monaco-lsp-client）**真实源码**采集 MON-SUP-01/02
// 缺失模块的参照输出，固化为 JSON，供 Dart 移植逐字段对照。
//
// 被采集的上游模块（全部是纯逻辑，不依赖 Electron/DOM）：
//   * `src/vs/platform/markers/common/markers.ts`
//       - `IMarkerData.makeKey` / `makeKeyOptionalMessage`
//       - `MarkerSeverity.toString` / `toStringPlural`
//     （MON-SUP-01 SUP-04「IMarkerData.makeKey 未移植」）
//   * `monaco-lsp-client/src/utils.ts`
//       - `Disposable` / `DisposableStore`（add/dispose/clear 幂等与自注册守卫）
//     （MON-SUP-02 LSP-08「无 DisposableStore」）
//
// 做法：用 esbuild 把上游 TS 打包成临时 ESM（**不落盘到仓库**，只写 /tmp），
// 在 Node 里真实执行上游代码得到结果，再写进仓库内的 JSON。Dart 侧测试只读该
// JSON，不需要 Node / 上游 checkout。因此参照物是「上游运行时产物」，不是 Dart 输出。
//
// 用法：
//   VSCODE_CHECKOUT=$HOME/Documents/Code/Html/vscode \
//   MONACO_CHECKOUT=$HOME/Documents/Code/Html/monaco-editor \
//     node test/monaco/diff/tools/collect_audit_support_reference.mjs
//
// 输出：test/monaco/diff/reference/audit-support/upstream_reference.json
//
// 复现性：两个上游 checkout 的 git HEAD 会被固定记录在 JSON 里；重跑会得到同一份
// 内容（`collect.mjs` 只做确定性映射，没有时间戳/随机数）。
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
const repoRoot = resolve(new URL('../../../../', import.meta.url).pathname);
const vscodeRoot =
  process.env.VSCODE_CHECKOUT ??
  join(process.env.HOME ?? '', 'Documents/Code/Html/vscode');
const monacoRoot =
  process.env.MONACO_CHECKOUT ??
  join(process.env.HOME ?? '', 'Documents/Code/Html/monaco-editor');
const esbuildBin = join(monacoRoot, 'node_modules/.bin/esbuild');

function git(args, cwd) {
  return execFileSync('git', args, { cwd, encoding: 'utf8' }).trim();
}

function sha256File(path) {
  return createHash('sha256').update(readFileSync(path)).digest('hex');
}

const upstreamModules = {
  markers: join(vscodeRoot, 'src/vs/platform/markers/common/markers.ts'),
  utils: join(monacoRoot, 'monaco-lsp-client/src/utils.ts'),
  contextkey: join(vscodeRoot, 'src/vs/platform/contextkey/common/contextkey.ts'),
};

// --- 1) 打包上游真实源码（临时目录，不进仓库） --------------------------------
const bundleDir = mkdtempSync(join(tmpdir(), 'semi-audit-support-ref-'));
const entryPath = join(bundleDir, 'entry.ts');
const bundlePath = join(bundleDir, 'bundle.mjs');
writeFileSync(
  entryPath,
  [
    `export * as markers from ${JSON.stringify(upstreamModules.markers)};`,
    `export * as utils from ${JSON.stringify(upstreamModules.utils)};`,
    `export * as contextkey from ${JSON.stringify(upstreamModules.contextkey)};`,
    '',
  ].join('\n'),
);
execFileSync(
  esbuildBin,
  [
    entryPath,
    '--bundle',
    '--platform=node',
    '--format=esm',
    '--log-level=warning',
    `--outfile=${bundlePath}`,
  ],
  { stdio: 'inherit' },
);
const upstream = await import(bundlePath);
const { IMarkerData, MarkerSeverity } = upstream.markers;
const { Disposable, DisposableStore } = upstream.utils;
const { ContextKeyExpr } = upstream.contextkey;

// --- 2) 采集：MARKER KEY ------------------------------------------------------
// 上游 `IMarkerData` 是扁平的 4 个 line/column 字段；Dart 侧 `MarkerData` 用
// `Range`。这里只发扁平字段，由 Dart 侧用 Range 转回去，保持输入形状一致。
const markerSeverityByName = {
  Hint: MarkerSeverity.Hint,
  Info: MarkerSeverity.Info,
  Warning: MarkerSeverity.Warning,
  Error: MarkerSeverity.Error,
};

/** @type {Array<{id: string, input: object}>} */
const markerCases = [
  { id: 'full', input: { source: 'ts', code: 'TS1005', severity: 'Error', message: 'expected ;', startLineNumber: 3, startColumn: 5, endLineNumber: 3, endColumn: 12 } },
  { id: 'minimal', input: { severity: 'Warning', message: 'm', startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 1 } },
  { id: 'no-source-no-code', input: { severity: 'Info', message: 'm', startLineNumber: 10, startColumn: 2, endLineNumber: 11, endColumn: 4 } },
  { id: 'code-object', input: { source: 'eslint', code: { value: 'no-unused-vars', target: 'https://eslint.org/x' }, severity: 'Error', message: 'unused', startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 5 } },
  { id: 'empty-message', input: { source: 's', code: 'c', severity: 'Hint', message: '', startLineNumber: 2, startColumn: 2, endLineNumber: 2, endColumn: 2 } },
  { id: 'separator-escape-source', input: { source: 'a¦b', code: 'c¦d', severity: 'Warning', message: 'm¦n', startLineNumber: 7, startColumn: 1, endLineNumber: 8, endColumn: 9 } },
  { id: 'all-empty-fields', input: { severity: 'Hint', message: 'm' , startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 1 } },
  { id: 'multi-digit', input: { source: 'ts', code: 'E2322', severity: 'Error', message: 'type', startLineNumber: 1234, startColumn: 56, endLineNumber: 1234, endColumn: 7890 } },
  // 上游 `makeKeyOptionalMessage` 只对 string 类型的 `code` 做 `typeof` 分支；数字
  // code 会落进 `markerData.code.value.replace(...)` 并抛 TypeError。这是上游真实
  // 行为（不是采集脚本缺陷），Dart 移植必须逐字保持一致，故把它也采进参照。
  { id: 'numeric-code-throws', input: { source: 'ts', code: 2322, severity: 'Error', message: 'type', startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 2 } },
];

function upstreamMarkerInput(input) {
  /** @type {any} */
  const data = {
    startLineNumber: input.startLineNumber,
    startColumn: input.startColumn,
    endLineNumber: input.endLineNumber,
    endColumn: input.endColumn,
    message: input.message,
    severity: markerSeverityByName[input.severity],
  };
  if (input.source !== undefined) data.source = input.source;
  if (input.code !== undefined) data.code = input.code;
  return data;
}

/** 上游抛错时记录错误类型，Dart 侧据此断言「同样抛错」。 */
function capture(fn) {
  try {
    return { value: fn() };
  } catch (e) {
    return { throws: { name: e.constructor?.name ?? typeof e, message: e.message } };
  }
}

const markerKeys = markerCases.map(({ id, input }) => {
  const data = upstreamMarkerInput(input);
  return {
    id,
    input,
    makeKey: capture(() => IMarkerData.makeKey(data)),
    makeKeyOptionalMessageTrue: capture(() =>
      IMarkerData.makeKeyOptionalMessage(data, true),
    ),
    makeKeyOptionalMessageFalse: capture(() =>
      IMarkerData.makeKeyOptionalMessage(data, false),
    ),
  };
});

const severityStrings = [
  ['Hint', MarkerSeverity.Hint],
  ['Info', MarkerSeverity.Info],
  ['Warning', MarkerSeverity.Warning],
  ['Error', MarkerSeverity.Error],
].map(([name, value]) => ({
  name,
  value,
  toString: MarkerSeverity.toString(value),
  toStringPlural: MarkerSeverity.toStringPlural(value),
}));
// 上游 `_displayStrings[a] || ''`：未知数值回退为空串。
severityStrings.push({
  name: 'Unknown',
  value: 0,
  toString: MarkerSeverity.toString(0),
  toStringPlural: MarkerSeverity.toStringPlural(0),
});
severityStrings.push({
  name: 'Unknown3',
  value: 3,
  toString: MarkerSeverity.toString(3),
  toStringPlural: MarkerSeverity.toStringPlural(3),
});

// --- 3) 采集：DISPOSABLE STORE ------------------------------------------------
/** 按顺序记录上游真实行为的分步轨迹。 */
function collectDisposableStoreTrace() {
  /** @type {string[]} */
  const events = [];
  /** @type {string[]} */
  const consoleWarnings = [];

  const originalWarn = console.warn;
  console.warn = (...args) => {
    // 只取上游警告正文（去掉栈与临时打包路径），否则参照文件每跑一次都会变。
    const raw = args[0];
    const text = raw instanceof Error ? raw.message : String(raw);
    consoleWarnings.push(text.split('\n')[0]);
  };
  try {
    const store = new DisposableStore();
    events.push(`initial-add-order:`);

    store.add({ dispose() { events.push('a'); } });
    store.add({ dispose() { events.push('b'); } });
    store.add({ dispose() { events.push('c'); } });
    store.dispose();
    events.push('after-first-dispose');
    store.dispose(); // 幂等：不应再触发任何 dispose
    store.clear(); // 已 dispose 后再 clear：上游 _toDispose 已空，直接 return
    events.push('after-second-dispose-and-clear');

    // 已 dispose 的 store 再 add：上游只 console.warn，不抛异常、不加入集合。
    const leaked = { dispose() { events.push('leaked'); } };
    const returned = store.add(leaked);
    events.push(`add-after-dispose-returned-same:${returned === leaked}`);
    store.dispose();
    events.push('after-third-dispose');

    // 自注册守卫：store.add(store) 必须抛错。
    const selfStore = new DisposableStore();
    let selfAddError = '';
    try {
      selfStore.add(selfStore);
    } catch (e) {
      selfAddError = e.message;
    }
    events.push(`self-add-threw:${selfAddError.length > 0}`);
    selfStore.dispose();

    // clear 与 dispose 的区别：clear 之后仍可继续 add（clear 不置 _isDisposed）。
    const clearable = new DisposableStore();
    clearable.add({ dispose() { events.push('clear-1'); } });
    clearable.clear();
    clearable.add({ dispose() { events.push('clear-2'); } });
    clearable.dispose();
    events.push('after-clear-then-add-then-dispose');

    // 重复 add 同一对象：上游用 Set，只保留一次。
    const setStore = new DisposableStore();
    let sameDisposeCount = 0;
    const same = { dispose() { sameDisposeCount++; } };
    setStore.add(same);
    setStore.add(same);
    setStore.dispose();
    events.push(`same-instance-dispose-count:${sameDisposeCount}`);

    // Disposable 子类：_register 走的也是同一个 store，dispose 后不再重复释放。
    const disposable = new Disposable();
    let baseDisposeCount = 0;
    class Sample extends Disposable {
      constructor() {
        super();
        this._register({ dispose() { baseDisposeCount++; } });
      }
    }
    const sample = new Sample();
    sample.dispose();
    sample.dispose();
    events.push(`disposable-register-dispose-count:${baseDisposeCount}`);
    events.push(`disposable-none-disposes:${(() => { let n = 0; Disposable.None.dispose(); n++; return n; })()}`);

    // Disposable 子类把自身注册到自己：_register 必须抛错。
    let selfRegisterError = '';
    class SelfRegistering extends Disposable {
      constructor() {
        super();
        try {
          this._register(this);
        } catch (e) {
          selfRegisterError = e.message;
        }
      }
    }
    new SelfRegistering().dispose();
    events.push(`disposable-self-register-threw:${selfRegisterError.length > 0}`);

    return {
      events,
      consoleWarnings,
      selfAddError,
      selfRegisterError,
      // 上游 `DisposableStore.DISABLE_DISPOSED_WARNING` 默认值。
      disableDisposedWarningDefault: DisposableStore.DISABLE_DISPOSED_WARNING,
      sameInstanceDisposeCount: sameDisposeCount,
      disposableRegisterDisposeCount: baseDisposeCount,
    };
  } finally {
    console.warn = originalWarn;
  }
}

const disposableStore = collectDisposableStoreTrace();

// --- 4) 采集：CONTEXT KEY COMPARISON -----------------------------------------
// 上游 `ContextKeyGreater/Smaller(+Equals)Expr`（MON-SUP-01 SUP-02 缺口：
// 「不支持 < / <= / > / >= 比较」）。输入是表达式 + 上下文值，输出是
// `deserialize(...).evaluate(context)`，以及 `serialize()` 归一化结果。
const contextKeyCompareCases = [
  // 上游 `contextkey.test.ts` → 'Greater, GreaterEquals, Smaller, SmallerEquals evaluate'
  ['a > 1', {}],
  ['a > 1', { a: 0 }],
  ['a > 1', { a: 1 }],
  ['a > 1', { a: 2 }],
  ['a > 1', { a: '0' }],
  ['a > 1', { a: '1' }],
  ['a > 1', { a: '2' }],
  ['a > 1', { a: 'a' }],
  ['a > 10', { a: 2 }],
  ['a > 10', { a: 11 }],
  ['a > 10', { a: '11' }],
  ['a > 10', { a: '2' }],
  ['a > 1.1', { a: 1 }],
  ['a > 1.1', { a: 2 }],
  ['a > 1.1', { a: 11 }],
  ['a > 1.1', { a: '1.1' }],
  ['a > 1.1', { a: '2' }],
  ['a > 1.1', { a: '11' }],
  ['a > b', { a: 'b' }],
  ['a > b', { a: 'c' }],
  ['a > b', { a: 1000 }],
  ['a >= 2', { a: '1' }],
  ['a >= 2', { a: '2' }],
  ['a >= 2', { a: '3' }],
  ['a < 2', { a: '1' }],
  ['a < 2', { a: '2' }],
  ['a < 2', { a: '3' }],
  ['a <= 2', { a: '1' }],
  ['a <= 2', { a: '2' }],
  ['a <= 2', { a: '3' }],
  // 补充边界：负数、指数、Infinity、前后空格、JS parseFloat 前缀解析、
  // 非数值左值（NaN）、以及比较运算与 && / || / ! 的组合优先级。
  ['a > -1', { a: 0 }],
  ['a > -1', { a: -2 }],
  ['a < -1', { a: -2 }],
  ['a >= -1.5', { a: -1.5 }],
  ['a > 1e3', { a: 1000 }],
  ['a > 1E3', { a: '1001' }],
  ['a > -Infinity', { a: 0 }],
  ['a < Infinity', { a: 1e9 }],
  ['a > 1', { a: '  2  ' }],
  ['a > 1', { a: '2px' }],
  ['a > 1', { a: '.5' }],
  ['a > 1', { a: true }],
  ['a > 1', { a: null }],
  ['a <= 1', { a: 'x' }],
  ['a >= 1', { a: 'x' }],
  ['a > 0 && b', { a: 1, b: true }],
  ['a > 0 && b', { a: 0, b: true }],
  ['a > 0 || b', { a: 0, b: true }],
  ['a > 0 || b', { a: 0, b: false }],
  ['!(a > 0)', { a: 1 }],
  ['!(a > 0)', { a: 0 }],
  ['a >= 1 && a < 3', { a: 2 }],
  ['a >= 1 && a < 3', { a: 3 }],
  ['(a > 0 || b) && c', { a: 0, b: true, c: true }],
];

function upstreamContext(values) {
  return {
    getValue(key) {
      return values[key];
    },
  };
}

const contextKeyComparisons = contextKeyCompareCases.map(([expression, values]) => {
  const parsed = ContextKeyExpr.deserialize(expression);
  return {
    expression,
    values,
    type: parsed ? parsed.constructor.name : null,
    serialized: parsed ? parsed.serialize() : null,
    evaluates: parsed ? parsed.evaluate(upstreamContext(values)) : null,
  };
});

// --- 5) 写盘 ------------------------------------------------------------------
const reference = {
  $schema: 'semi_design_flutter/audit_support_upstream_reference@1',
  description:
    '由 test/monaco/diff/tools/collect_audit_support_reference.mjs 用上游真实源码（esbuild 打包后在 Node 执行）采集，供 Dart 移植逐字段对照。不包含任何 Dart 输出。',
  upstream: {
    vscode: {
      path: vscodeRoot,
      commit: git(['rev-parse', 'HEAD'], vscodeRoot),
      commitShort: git(['rev-parse', '--short', 'HEAD'], vscodeRoot),
      modules: {
        markers: {
          path: 'src/vs/platform/markers/common/markers.ts',
          sha256: sha256File(upstreamModules.markers),
        },
        contextkey: {
          path: 'src/vs/platform/contextkey/common/contextkey.ts',
          sha256: sha256File(upstreamModules.contextkey),
        },
      },
    },
    monacoEditor: {
      path: monacoRoot,
      commit: git(['rev-parse', 'HEAD'], monacoRoot),
      commitShort: git(['rev-parse', '--short', 'HEAD'], monacoRoot),
      modules: {
        utils: {
          path: 'monaco-lsp-client/src/utils.ts',
          sha256: sha256File(upstreamModules.utils),
        },
      },
    },
  },
  markerKey: {
    separator: '¦',
    cases: markerKeys,
    severityStrings,
  },
  disposableStore,
  contextKeyComparisons,
};

const outDir = join(
  repoRoot,
  'test/monaco/diff/reference/audit-support',
);
mkdirSync(outDir, { recursive: true });
const outFile = join(outDir, 'upstream_reference.json');
writeFileSync(outFile, JSON.stringify(reference, null, 2) + '\n');
console.log(
  `wrote ${outFile}\n` +
    `  vscode=${reference.upstream.vscode.commitShort} ` +
    `monaco=${reference.upstream.monacoEditor.commitShort}\n` +
    `  markerCases=${markerKeys.length} ` +
    `severities=${severityStrings.length} ` +
    `storeEvents=${disposableStore.events.length} ` +
    `comparisons=${contextKeyComparisons.length}`,
);
