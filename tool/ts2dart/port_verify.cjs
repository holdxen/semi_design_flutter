#!/usr/bin/env node
/*
 * port_verify.cjs — verification gate for the TS→Dart 1:1 port.
 *
 * Checks:
 *  1. Every PORT_PROGRESS.md row has an existing Dart target.
 *  2. Upstream (vscode) source files exist and match a hash lock (drift).
 *  3. docs/port-results/*.json batches: analyze errors, replay failures.
 *  4. "tested" rows without a result record (warning).
 *  5. Dart files under lib/src/monaco not listed in the ledger (warning).
 *
 * Usage:
 *   node tool/ts2dart/port_verify.cjs [options]
 * Options:
 *   --upstream <dir>    vscode src/vs dir (default env VSCodeSrc or the known path)
 *   --ledger <file>     default lib/src/monaco/PORT_PROGRESS.md
 *   --results <dir>     default docs/port-results
 *   --lock <file>       default docs/port-results/upstream_hashes.json
 *   --update-lock       write the hash lock instead of comparing
 *   --strict            exit 1 on failures/drift (CI gate)
 *   --json              machine-readable output
 *   --list-uncovered    print uncovered Dart files (up to 50)
 */
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');

function arg(name, fallback) {
  const i = process.argv.indexOf(name);
  return i >= 0 && i + 1 < process.argv.length ? process.argv[i + 1] : fallback;
}
const has = (name) => process.argv.includes(name);

const REPO = process.cwd();
const UPSTREAM = path.resolve(
  arg('--upstream', process.env.VSCodeSrc || '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs')
);
const UPSTREAM2 = path.resolve(
  arg('--upstream2', process.env.MonacoSrc || '/Users/zhouguiqing/Documents/Code/Html/monaco-editor/src')
);
const LEDGER = path.resolve(REPO, arg('--ledger', 'lib/src/monaco/PORT_PROGRESS.md'));
const RESULTS_DIR = path.resolve(REPO, arg('--results', 'docs/port-results'));
const LOCK = path.resolve(REPO, arg('--lock', 'docs/port-results/upstream_hashes.json'));
const UPDATE_LOCK = has('--update-lock');
const STRICT = has('--strict');
const JSON_OUT = has('--json');
const LIST_UNCOVERED = has('--list-uncovered');

function sha256(file) {
  return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}
function walk(dir, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(p, out);
    else out.push(p);
  }
  return out;
}
function isOk(v) {
  if (v == null) return true;
  if (typeof v === 'string') {
    const s = v.trim().toLowerCase();
    if (s.startsWith('fail')) return false;
    if (s.startsWith('pass') || s.includes('all green')) return true;
    const m = s.match(/(\d+)\s*errors?/);
    if (m && Number(m[1]) > 0) return false;
    return true;
  }
  if (typeof v === 'object') {
    if (typeof v.errors === 'number' && v.errors > 0) return false;
    if (typeof v.failed === 'number' && v.failed > 0) return false;
    if (typeof v.tests === 'number') return Number(v.passed || 0) === v.tests;
    if (typeof v.result === 'string') return isOk(v.result);
    return true;
  }
  return true;
}

function rel(p) {
  return path.relative(REPO, p).split(path.sep).join('/');
}

const errors = [];
const warnings = [];

// ---- ledger ---------------------------------------------------------------
const ledgerText = fs.readFileSync(LEDGER, 'utf8');
const rows = [];
for (const line of ledgerText.split(/\r?\n/)) {
  const m = line.match(/^\|\s*(\d+)\s*\|\s*([^|]+?)\s*\|\s*`([^`]+)`\s*\|\s*`([^`]+)`\s*\|\s*([^|]+?)\s*\|$/);
  if (!m) continue;
  rows.push({
    row: Number(m[1]),
    layer: m[2].trim(),
    source: m[3],
    dart: m[4],
    status: m[5].trim(),
  });
}
const tested = rows.filter((r) => r.status === 'tested').length;
const pending = rows.filter((r) => r.status === 'pending').length;
const other = rows.length - tested - pending;

// ---- dart targets ---------------------------------------------------------
const targets = new Set(rows.map((r) => r.dart));
const missingTargets = [];
const pendingMissingTargets = [];
for (const r of rows) {
  if (!fs.existsSync(path.join(REPO, r.dart))) {
    if (r.status === 'pending') pendingMissingTargets.push(r);
    else missingTargets.push(r);
  }
}
if (missingTargets.length) {
  errors.push(`${missingTargets.length} non-pending ledger Dart targets are missing`);
}
if (pendingMissingTargets.length) {
  warnings.push(`${pendingMissingTargets.length} pending rows have no Dart target yet (expected)`);
}

// ---- upstream existence + hashes -----------------------------------------
const upstreamHashes = {};
const missingUpstream = [];
for (const r of rows) {
  const candidates = [path.join(UPSTREAM, r.source), path.join(UPSTREAM2, r.source)];
  const found = candidates.find((p) => fs.existsSync(p));
  if (!found) {
    missingUpstream.push(r);
    continue;
  }
  upstreamHashes[r.source] = sha256(found);
}
if (missingUpstream.length) {
  warnings.push(`${missingUpstream.length} upstream sources not found under either upstream root`);
}

let lockInfo = null;
let drift = { changed: [], added: [], removed: [] };
const upstreamCommit = (() => {
  try {
    return execFileSync('git', ['-C', path.resolve(UPSTREAM, '../..'), 'rev-parse', '--short', 'HEAD'], {
      stdio: ['ignore', 'pipe', 'ignore'],
    }).toString().trim();
  } catch { return null; }
})();

if (UPDATE_LOCK) {
  fs.mkdirSync(path.dirname(LOCK), { recursive: true });
  const data = {
    commit: upstreamCommit,
    generatedAt: new Date().toISOString(),
    count: Object.keys(upstreamHashes).length,
    files: Object.fromEntries(Object.entries(upstreamHashes).sort(([a], [b]) => a.localeCompare(b))),
  };
  fs.writeFileSync(LOCK, JSON.stringify(data, null, 2) + '\n');
  lockInfo = { commit: upstreamCommit, count: data.count, updated: true };
} else if (fs.existsSync(LOCK)) {
  const prev = JSON.parse(fs.readFileSync(LOCK, 'utf8'));
  lockInfo = { commit: prev.commit, count: prev.count || Object.keys(prev.files || {}).length, updated: false };
  const files = prev.files || {};
  for (const [src, hash] of Object.entries(upstreamHashes)) {
    if (!(src in files)) drift.added.push(src);
    else if (files[src] !== hash) drift.changed.push(src);
  }
  for (const src of Object.keys(files)) {
    if (!(src in upstreamHashes)) drift.removed.push(src);
  }
  if (drift.added.length || drift.changed.length || drift.removed.length) {
    warnings.push(
      `upstream drift vs lock: ${drift.changed.length} changed, ${drift.added.length} new, ${drift.removed.length} removed` +
        (prev.commit ? ` (lock commit ${prev.commit}, upstream ${upstreamCommit || '?'})` : '')
    );
  }
} else {
  warnings.push(`hash lock missing (${rel(LOCK)}); run with --update-lock`);
}

// ---- truth/replay results -------------------------------------------------
let resultFiles = [];
try {
  resultFiles = fs.readdirSync(RESULTS_DIR).filter((f) => /^batch\d+\.json$/.test(f));
} catch { /* no results dir */ }
const resultFailures = [];
const regressionWarnings = [];
const resultByDart = new Map();
let truthCases = 0;
for (const f of resultFiles) {
  const full = path.join(RESULTS_DIR, f);
  let j;
  try { j = JSON.parse(fs.readFileSync(full, 'utf8')); } catch { continue; }
  if (j.dart) resultByDart.set(j.dart, full);
  const cases = Number(j.truthCases || 0);
  truthCases += cases;
  const analyzeOk = isOk(j.analyze);
  const replayOk = isOk(j.replay);
  const regOk = isOk(j.regression);
  if (!analyzeOk || !replayOk) {
    resultFailures.push({ file: rel(full), analyzeOk, replayOk });
  }
  if (!regOk) regressionWarnings.push(rel(full));
}
if (resultFailures.length) {
  errors.push(`${resultFailures.length} truth/replay result batches are failing`);
}
if (regressionWarnings.length) {
  warnings.push(`${regressionWarnings.length} batches record pre-existing repo-wide regression failures (not batch failures)`);
}

// tested rows without a recorded result (warning only; older batches predate results/)
const testedWithoutRecord = rows.filter(
  (r) => r.status === 'tested' && !resultByDart.has(r.dart)
);
if (testedWithoutRecord.length) {
  warnings.push(`${testedWithoutRecord.length} tested rows have no docs/port-results record`);
}

// ---- uncovered Dart files -------------------------------------------------
const monacoDir = path.join(REPO, 'lib/src/monaco');
const dartFiles = walk(monacoDir).filter((p) => p.endsWith('.dart')).map(rel);
const uncovered = dartFiles.filter((p) => !targets.has(p));
if (uncovered.length) {
  warnings.push(`${uncovered.length} Dart files under lib/src/monaco are not in the ledger`);
}

// ---- report ---------------------------------------------------------------
const summary = {
  ledger: { rows: rows.length, tested, pending, other },
  targets: { missing: missingTargets.length, pendingMissing: pendingMissingTargets.length },
  upstream: {
    dir: UPSTREAM,
    dir2: UPSTREAM2,
    commit: upstreamCommit,
    present: Object.keys(upstreamHashes).length,
    missing: missingUpstream.length,
    lock: lockInfo,
    drift,
  },
  results: { batches: resultFiles.length, truthCases, failures: resultFailures.length, regressionWarnings: regressionWarnings.length },
  testedWithoutRecord: testedWithoutRecord.length,
  uncoveredDartFiles: uncovered.length,
  errors,
  warnings,
  ok: errors.length === 0 && (!STRICT || (drift.changed.length + drift.added.length + drift.removed.length === 0)),
};

if (JSON_OUT) {
  console.log(JSON.stringify(summary, null, 2));
} else {
  console.log('Port verification');
  console.log(`  ledger rows        : ${rows.length} (tested ${tested}, pending ${pending}, other ${other})`);
  console.log(`  missing Dart targets: ${missingTargets.length} (pending missing ${pendingMissingTargets.length})`);
  console.log(`  upstream present   : ${Object.keys(upstreamHashes).length} / ${rows.length} (missing ${missingUpstream.length})`);
  console.log(`  upstream roots     : ${UPSTREAM} | ${UPSTREAM2}`);
  if (lockInfo) console.log(`  hash lock          : ${lockInfo.updated ? 'updated' : 'compared'} (${lockInfo.count} files, commit ${lockInfo.commit || '?'})`);
  if (drift.changed.length || drift.added.length || drift.removed.length) {
    console.log(`  upstream drift     : ${drift.changed.length} changed, ${drift.added.length} new, ${drift.removed.length} removed`);
  }
  console.log(`  truth batches      : ${resultFiles.length} (${truthCases} cases, ${resultFailures.length} failing, ${regressionWarnings.length} pre-existing regression warnings)`);
  console.log(`  tested w/o record  : ${testedWithoutRecord.length}`);
  console.log(`  uncovered Dart     : ${uncovered.length}`);
  if (missingTargets.length) {
    console.log('  missing targets    :');
    for (const r of missingTargets.slice(0, 10)) console.log(`    - row ${r.row}: ${r.dart}`);
  }
  if (resultFailures.length) {
    console.log('  failing results    :');
    for (const f of resultFailures.slice(0, 10)) console.log(`    - ${f.file}`);
  }
  if (LIST_UNCOVERED) {
    console.log('  uncovered files    :');
    for (const p of uncovered.slice(0, 50)) console.log(`    - ${p}`);
    if (uncovered.length > 50) console.log(`    ... and ${uncovered.length - 50} more`);
  }
  for (const w of warnings) console.log(`  WARN: ${w}`);
  for (const e of errors) console.log(`  ERROR: ${e}`);
  console.log(`  result             : ${summary.ok ? (warnings.length ? 'OK (with warnings)' : 'OK') : 'FAIL'}`);
}

process.exit(summary.ok ? 0 : 1);
