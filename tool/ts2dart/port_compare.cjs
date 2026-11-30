#!/usr/bin/env node
/*
 * port_compare.cjs — loop-compare every ledger TS→Dart pair structurally.
 *
 * For each `PORT_PROGRESS.md` row that has a Dart target it extracts the
 * upstream declarations (classes/classes members/functions/enums/interfaces/
 * const objects/type aliases) with the TypeScript compiler API, extracts the
 * Dart counterparts with a small comment/string-aware scanner, and reports:
 *
 *   missing-decl   upstream top-level declaration not declared in the Dart file
 *   missing-member upstream class member not declared in the Dart class
 *   arity          method exists in both but parameter counts differ
 *   const-value    same-name primitive const with a different value
 *   stub           Dart file contains an explicit not-implemented marker
 *   short          Dart file is suspiciously smaller than upstream
 *
 * Usage:
 *   node tool/ts2dart/port_compare.cjs [--json] [--strict] [--filter TEXT]
 *        [--errors-only] [--limit N] [--out FILE]
 */
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const { execFileSync } = require('child_process');

const DART = process.env.DART_BIN || '/Users/zhouguiqing/fvm/versions/stable/bin/dart';
const DART_PACKAGES =
  process.env.DART_PACKAGES ||
  '/Users/zhouguiqing/fvm/versions/stable/packages/flutter_tools/.dart_tool/package_config.json';

const REPO = process.cwd();
const UPSTREAM = process.env.VSCodeSrc || '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const UPSTREAM2 = process.env.MonacoSrc || '/Users/zhouguiqing/Documents/Code/Html/monaco-editor/src';
const LEDGER = path.join(REPO, 'lib/src/monaco/PORT_PROGRESS.md');

const argv = process.argv.slice(2);
const has = (f) => argv.includes(f);
const val = (f, d) => {
  const i = argv.indexOf(f);
  return i >= 0 && i + 1 < argv.length ? argv[i + 1] : d;
};
const JSON_OUT = has('--json');
const STRICT = has('--strict');
const ERRORS_ONLY = has('--errors-only');
const FILTER = val('--filter', '');
const LIMIT = Number(val('--limit', '0'));
const OUT = path.resolve(REPO, val('--out', 'docs/port-results/port_compare.json'));
const FAIL_ON_NEW = has('--fail-on-new');
let baseline = null;
try { baseline = JSON.parse(fs.readFileSync(OUT, 'utf8')); } catch { /* first run */ }
const findingKey = (f) => `${f.source}\u0000${f.kind}\u0000${f.detail.replace(/ ts=.*$/, '')}`;

// ---------------------------------------------------------------- ledger ----
function readLedger() {
  const rows = [];
  const text = fs.readFileSync(LEDGER, 'utf8');
  for (const line of text.split(/\r?\n/)) {
    const m = line.match(/^\|\s*(\d+)\s*\|\s*([^|]+?)\s*\|\s*`([^`]+)`\s*\|\s*`([^`]+)`\s*\|\s*([^|]+?)\s*\|$/);
    if (!m) continue;
    rows.push({ row: Number(m[1]), layer: m[2].trim(), source: m[3], dart: m[4], status: m[5].trim() });
  }
  return rows;
}

// ------------------------------------------------------------------- TS -----
function tsParamInfo(params) {
  let required = 0;
  let total = 0;
  for (const p of params) {
    if (ts.isParameter(p)) {
      total++;
      if (!p.questionToken && !p.initializer && !p.dotDotDotToken) required++;
    }
  }
  return { total, required };
}

function tsClassInfo(node) {
  const members = new Map();
  const add = (name, info) => {
    if (!name) return;
    const prev = members.get(name);
    if (!prev || (info.arity != null && prev.arity == null)) members.set(name, info);
  };
  for (const m of node.members) {
    if (ts.isConstructorDeclaration(m)) {
      add('constructor', { kind: 'constructor', ...tsParamInfo(m.parameters) });
      for (const p of m.parameters) {
        if (!ts.isParameter(p) || !ts.isIdentifier(p.name)) continue;
        if (p.modifiers && p.modifiers.length) {
          add(p.name.text, { kind: 'property' });
        }
      }
    } else if (ts.isMethodDeclaration(m) || ts.isMethodSignature(m)) {
      const name = memberName(m.name);
      add(name, { kind: 'method', ...tsParamInfo(m.parameters) });
    } else if (ts.isGetAccessor(m) || ts.isGetAccessorDeclaration(m)) {
      add(memberName(m.name), { kind: 'getter' });
    } else if (ts.isSetAccessor(m) || ts.isSetAccessorDeclaration(m)) {
      add(memberName(m.name), { kind: 'setter' });
    } else if (ts.isPropertyDeclaration(m) || ts.isPropertySignature(m)) {
      add(memberName(m.name), { kind: 'property' });
    } else if (ts.isIndexSignatureDeclaration(m)) {
      // skip
    }
  }
  return { kind: 'class', members };
}

function memberName(name) {
  if (!name) return null;
  if (ts.isIdentifier(name) || ts.isPrivateIdentifier(name)) return name.text;
  if (ts.isStringLiteral(name) || ts.isNumericLiteral(name)) return name.text;
  if (ts.isComputedPropertyName(name)) return name.expression?.getText?.() || null;
  return null;
}

function literalValue(node) {
  if (!node) return null;
  if (ts.isStringLiteral(node) || ts.isNoSubstitutionTemplateLiteral(node)) return node.text;
  if (ts.isNumericLiteral(node)) return String(Number(node.text));
  if (node.kind === ts.SyntaxKind.TrueKeyword) return 'true';
  if (node.kind === ts.SyntaxKind.FalseKeyword) return 'false';
  if (node.kind === ts.SyntaxKind.NullKeyword) return 'null';
  if (ts.isPrefixUnaryExpression(node) && (node.operator === ts.SyntaxKind.MinusToken || node.operator === ts.SyntaxKind.PlusToken)) {
    const inner = literalValue(node.operand);
    if (inner == null || !/^-?\d+(\.\d+)?$/.test(inner)) return null;
    return node.operator === ts.SyntaxKind.MinusToken ? String(-Number(inner)) : inner;
  }
  return null;
}

function extractTs(file) {
  const text = fs.readFileSync(file, 'utf8');
  const sf = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, file.endsWith('.tsx') ? ts.ScriptKind.TSX : ts.ScriptKind.TS);
  const decls = new Map();
  const consts = new Map();
  const add = (name, info) => {
    if (!name) return;
    if (!decls.has(name)) decls.set(name, info);
  };

  const visitStatements = (statements) => {
    for (const st of statements) {
      if (ts.isClassDeclaration(st) && st.name) {
        add(st.name.text, tsClassInfo(st));
      } else if (ts.isFunctionDeclaration(st) && st.name) {
        add(st.name.text, { kind: 'function', ...tsParamInfo(st.parameters) });
      } else if (ts.isEnumDeclaration(st) && st.name) {
        add(st.name.text, { kind: 'enum', members: new Map(st.members.map((m) => [memberName(m.name), { kind: 'enum-member' }])) });
      } else if (ts.isInterfaceDeclaration(st) && st.name) {
        const info = tsClassInfo(st);
        add(st.name.text, { kind: 'interface', members: info.members });
      } else if (ts.isTypeAliasDeclaration(st) && st.name) {
        add(st.name.text, { kind: 'typeAlias', members: new Map() });
      } else if (ts.isVariableStatement(st)) {
        const isConstDecl = (st.declarationList.flags & ts.NodeFlags.Const) !== 0;
        for (const d of st.declarationList.declarations) {
          if (!ts.isIdentifier(d.name)) continue;
          const name = d.name.text;
          if (d.type && ts.isTypeLiteralNode(d.type)) {
            const members = new Map();
            for (const m of d.type.members) {
              if (ts.isMethodSignature(m)) members.set(memberName(m.name), { kind: 'method', ...tsParamInfo(m.parameters) });
              else if (ts.isPropertySignature(m)) members.set(memberName(m.name), { kind: 'property' });
            }
            add(name, { kind: 'object', members });
          } else if (d.initializer && ts.isObjectLiteralExpression(d.initializer)) {
            const members = new Map();
            for (const p of d.initializer.properties) {
              if (ts.isPropertyAssignment(p)) {
                const v = literalValue(p.initializer);
                members.set(memberName(p.name), { kind: 'property' });
                if (v != null && isConstDecl) consts.set(name + '.' + memberName(p.name), v);
              } else if (ts.isMethodDeclaration(p)) {
                members.set(memberName(p.name), { kind: 'method', ...tsParamInfo(p.parameters) });
              }
            }
            add(name, { kind: 'object', members });
          } else {
            add(name, { kind: 'variable' });
            const v = literalValue(d.initializer);
            if (v != null && isConstDecl) consts.set(name, v);
          }
        }
      } else if (ts.isModuleDeclaration(st) && st.body && ts.isModuleBlock(st.body)) {
        // `export namespace Foo { ... }` → members shown as Foo.bar
        const prefix = st.name.text;
        const before = new Set(decls.keys());
        visitStatements(st.body.statements);
        // Namespace members are exported as plain names (`n.node`, `n.elem`);
        // Dart ports declare them at top level, so keep the bare name.
        void prefix;
      }
    }
  };
  visitStatements(sf.statements);
  return { decls, consts, lines: text.split(/\r?\n/).length, text };
}

// ------------------------------------------------------------------ Dart ----
const ID = '[A-Za-z_$][\\w$]*';
const MODS = '(?:(?:abstract|base|final|sealed|interface|mixin|augment)\\s+)*';

/** Mask comments and string literals, preserving length/newlines. */
function maskDart(src) {
  const out = new Array(src.length);
  const n = src.length;
  let i = 0;
  const blank = (from, to) => {
    for (let k = from; k < to && k < n; k++) out[k] = src[k] === '\n' ? '\n' : ' ';
  };
  while (i < n) {
    const ch = src[i];
    if (ch === '/' && src[i + 1] === '/') {
      const to = src.indexOf('\n', i);
      const end = to < 0 ? n : to;
      blank(i, end);
      i = end;
    } else if (ch === '/' && src[i + 1] === '*') {
      // Dart block comments nest.
      let depth = 1;
      let j = i + 2;
      while (j < n && depth > 0) {
        if (src[j] === '/' && src[j + 1] === '*') { depth++; j += 2; }
        else if (src[j] === '*' && src[j + 1] === '/') { depth--; j += 2; }
        else j++;
      }
      blank(i, j);
      i = j;
    } else if (ch === "'" || ch === '"') {
      const raw = i > 0 && src[i - 1] === 'r' && !/[\w$]/.test(src[i - 2] || '');
      const triple = src[i + 1] === ch && src[i + 2] === ch;
      const start = i;
      i += triple ? 3 : 1;
      let closed = false;
      while (i < n) {
        if (!raw && src[i] === '\\') { i += 2; continue; }
        if (triple ? src[i] === ch && src[i + 1] === ch && src[i + 2] === ch : src[i] === ch) {
          i += triple ? 3 : 1;
          closed = true;
          break;
        }
        if (!triple && src[i] === '\n') break;
        i++;
      }
      if (!closed) i = Math.max(i, start + 1);
      blank(start, i);
    } else {
      out[i] = ch;
      i++;
    }
  }
  return out.join('');
}

/** Count parameters of the call at `open` (index of '('). */
function paramCount(masked, open) {
  let depth = 0;
  let angle = 0;
  let curly = 0;
  const segments = [];
  let start = open + 1;
  for (let i = open; i < masked.length; i++) {
    const ch = masked[i];
    if (ch === '(') depth++;
    else if (ch === ')') {
      depth--;
      if (depth === 0) {
        const tail = masked.slice(start, i).trim();
        if (tail) segments.push(tail);
        break;
      }
    } else if (ch === ',' && depth === 1 && angle === 0 && curly === 0) {
      segments.push(masked.slice(start, i).trim());
      start = i + 1;
    } else if (ch === '<') angle++;
    else if (ch === '>') angle = Math.max(0, angle - 1);
    else if (ch === '{') curly++;
    else if (ch === '}') curly = Math.max(0, curly - 1);
  }
  const parsed = segments.filter(Boolean);
  let required = 0;
  for (const seg of parsed) {
    const s = seg.trim();
    if (s === '') continue;
    if (s.startsWith('{') || s.startsWith('[')) continue; // named/optional groups
    if (s.includes('=')) continue;
    required++;
  }
  return { total: parsed.length, required };
}

/** Interior text of the brace block opening at `open` (masked source). */
function braceInner(masked, open) {
  let d = 1;
  let i = open + 1;
  for (; i < masked.length && d > 0; i++) {
    if (masked[i] === '{') d++;
    else if (masked[i] === '}') d--;
  }
  return masked.slice(open + 1, Math.max(open + 1, i - 1));
}

/** Split a Dart enum body into member names (top-level commas only). */
function parseEnumMembers(inner, out) {
  let depth = 0;
  let start = 0;
  const parts = [];
  for (let i = 0; i < inner.length; i++) {
    const ch = inner[i];
    if (ch === '(' || ch === '[' || ch === '{') depth++;
    else if (ch === ')' || ch === ']' || ch === '}') depth = Math.max(0, depth - 1);
    else if (ch === ',' && depth === 0) { parts.push(inner.slice(start, i)); start = i + 1; }
  }
  parts.push(inner.slice(start));
  for (const part of parts) {
    const seg = part.trim().replace(/^@[A-Za-z_$][\w$.]*(?:\([^)]*\))?\s*/, '');
    const m = seg.match(new RegExp(`^(${ID})`));
    if (m && m[1] !== 'const') out.set(m[1], { kind: 'enum-member' });
  }
}

function extractDart(file) {
  const text = fs.readFileSync(file, 'utf8');
  const masked = maskDart(text);
  const classes = new Map();
  const functions = new Map();
  const typedefs = new Set();
  const enums = new Map();
  const consts = new Map();
  const membersOf = new Map();

  const lineList = masked.split('\n');
  let depth = 0;
  let offset = 0;
  const stack = [];
  const TYPE = '[A-Za-z_$][\\w$<>?,\\[\\]\\. ]*';
  const ANN = '(?:@[A-Za-z_$][\\w$.]*(?:\\([^)]*\\))?[ \\t]+)*';

  for (const full of lineList) {
    const lineOffset = offset;
    offset += full.length + 1;

    // Long lines are comments/masked blobs often; only declarations live in
    // the head of a line (dart format guarantees that).
    const raw = full.length > 600 ? full.slice(0, 600) : full;
    const lead = raw.length - raw.trimStart().length;
    const probe = raw.slice(lead).trimEnd();
    const head = probe.slice(0, 400);
    if (!probe) {
      depth += (raw.match(/\{/g) || []).length - (raw.match(/\}/g) || []).length;
      continue;
    }

    const opens = (raw.match(/\{/g) || []).length;
    const closes = (raw.match(/\}/g) || []).length;
    const wasDepth = depth;
    const atTop = depth === 0;
    const top = stack.length ? stack[stack.length - 1] : null;
    const inClass = !!top && !top.pending && depth === top.bodyDepth;

    const absOpen = (idx) => lineOffset + lead + idx;

    if (atTop) {
      let m;
      if ((m = head.match(new RegExp(`^(?:(?:abstract|base|final|sealed|interface|mixin|augment)\\s+)*class\\s+(${ID})`))) ||
          (m = head.match(new RegExp(`^(?:(?:abstract|base|final|sealed|interface)\\s+)*mixin\\s+(${ID})`))) ||
          (m = head.match(new RegExp(`^extension(?:\\s+type)?\\s+(${ID})`)))) {
        classes.set(m[1], { kind: 'class' });
        membersOf.set(m[1], new Map());
        stack.push({ name: m[1], bodyDepth: depth + 1, pending: opens === 0 });
      } else if ((m = head.match(new RegExp(`^enum\\s+(${ID})`)))) {
        const members = new Map();
        enums.set(m[1], members);
        membersOf.set(m[1], members);
        const brace = head.indexOf('{');
        if (brace >= 0) parseEnumMembers(braceInner(masked, lineOffset + lead + brace), members);
      } else if ((m = head.match(new RegExp(`^typedef\\s+(?:[\\w<>?, ]+\\s+)?(${ID})`)))) {
        typedefs.add(m[1]);
      } else if ((m = head.match(new RegExp(`^(?:const|final|var|late\\s+(?:final|var))\\s+(?:${TYPE}\\s+)?(${ID})\\s*=`)))) {
        const tail = head.slice(head.indexOf('=') + 1).trim();
        const lit = tail.match(/^'([^']*)'/) || tail.match(/^"([^"]*)"/) || tail.match(/^(-?\d+(?:\.\d+)?)\b/);
        if (lit) consts.set(m[1], lit[1]);
        else if (/^[A-Za-z_$][\w$]*$/.test(tail)) consts.set(m[1], tail);
        // `const int A = 1, B = 2;`
        for (const dm of tail.matchAll(/,\s*([A-Za-z_$][\w$]*)\s*=/g)) {
          const after = tail.slice(tail.indexOf(dm[1], tail.indexOf(dm[0])) + dm[1].length).match(/=\s*(-?\d+(?:\.\d+)?)\b/);
          if (after) consts.set(dm[1], String(Number(after[1])));
        }
      } else if ((m = head.match(new RegExp(`^${TYPE}\\s+get\\s+(${ID})`)))) {
        functions.set(m[1], { total: 0, required: 0 });
      } else if ((m = head.match(new RegExp(`^${TYPE}\\s+(${ID})\\s*(?:<[^()<>]*?>)?\\s*\\(`)))) {
        const name = m[1];
        if (!['if', 'for', 'while', 'switch', 'catch', 'return', 'assert', 'new', 'const', 'await'].includes(name)) {
          functions.set(name, paramCount(masked, absOpen(head.indexOf('(', m.index))));
        }
      }
    } else if (inClass) {
      const clsMembers = membersOf.get(top.name);
      let m;
      if ((m = head.match(new RegExp(`^${ANN}(?:const\\s+)?(?:factory\\s+)?(${ID})(?:\\.[A-Za-z_$][\\w$]*)?\\s*\\(`))) && m[1] === top.name) {
        const open = absOpen(head.indexOf('(', m.index));
        clsMembers.set('constructor', { kind: 'constructor', ...paramCount(masked, open) });
        const body = masked.slice(open, Math.min(open + 4000, masked.length));
        for (const pm of body.matchAll(/\bthis\.([A-Za-z_$][\w$]*)/g)) {
          clsMembers.set(pm[1], { kind: 'property' });
        }
      } else if ((m = head.match(new RegExp(`^${ANN}(?:static\\s+|external\\s+|covariant\\s+)*${TYPE}\\s+(${ID})\\s*(?:<[^()<>]*?>)?\\s*\\(`)))) {
        const name = m[1];
        if (!['if', 'for', 'while', 'switch', 'catch', 'return', 'assert', 'super', 'this'].includes(name)) {
          clsMembers.set(name, { kind: 'method', ...paramCount(masked, absOpen(head.indexOf('(', m.index))) });
        }
      } else if ((m = head.match(new RegExp(`^${ANN}(?:static\\s+|external\\s+|covariant\\s+)*${TYPE}\\s+get\\s+(${ID})`)))) {
        clsMembers.set(m[1], { kind: 'getter' });
      } else if ((m = head.match(new RegExp(`^${ANN}(?:static\\s+|external\\s+|covariant\\s+)*${TYPE}\\s+set\\s+(${ID})`)))) {
        clsMembers.set(m[1], { kind: 'setter' });
      } else if ((m = head.match(new RegExp(`^${ANN}(?:static\\s+|final\\s+|const\\s+|late\\s+|external\\s+|covariant\\s+)*${TYPE}\\s+(${ID})\\s*(?:=|;|,|\\{|\\()`)))) {
        const name = m[1];
        const val = head.slice(head.indexOf(name, m.index) + name.length).match(/=\s*(-?\d+(?:\.\d+)?)\s*;/);
        if (val) consts.set(top.name + '.' + name, String(Number(val[1])));
        clsMembers.set(name, { kind: 'field' });
        // `static const int A = 65, B = 66;` declares several fields.
        for (const dm of head.matchAll(/,\s*([A-Za-z_$][\w$]*)\s*=/g)) clsMembers.set(dm[1], { kind: 'field' });
      }
    }

    depth = wasDepth + opens - closes;
    if (stack.length) {
      const s = stack[stack.length - 1];
      if (s.pending && depth > wasDepth) s.pending = false;
      if (!s.pending && depth < s.bodyDepth) stack.pop();
    }
  }

  return { classes, functions, typedefs, enums, consts, membersOf, lines: lineList.length, text, masked };
}

// ---------------------------------------------------------------- compare ----
const STUB_PATTERNS = [
  /UnimplementedError/, /UnsupportedError\(/, /\bTODO\b/, /FIXME/, /not implemented/i,
  /未实现/, /简化实现/, /占位实现/, /placeholder/i, /no-?op\b/i,
];
const IGNORED_TS_KINDS = new Set(['interface', 'typeAlias']);

function nameVariants(name) {
  // Dart cannot use some JS identifiers verbatim (`with`, `default`, ...),
  // so ports sometimes add/remove a trailing or leading underscore.
  const base = name.replace(/^_+/, '');
  const lower = base ? base[0].toLowerCase() + base.slice(1) : base;
  return [...new Set([name, base, base + '_', '_' + base, lower])].filter(Boolean);
}

function wordIn(masked, name) {
  return nameVariants(name).some(
    (v) => new RegExp(`\\b${v.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`).test(masked)
  );
}

function compare(row, tsInfo, dartInfo) {
  const findings = [];
  const push = (sev, kind, detail) => findings.push({ sev, kind, detail });
  const dartDeclNames = new Set([...dartInfo.classes.keys(), ...dartInfo.functions.keys(), ...dartInfo.typedefs, ...dartInfo.enums.keys()]);

  for (const [name, info] of tsInfo.decls) {
    // Skip pure type-only declarations unless the Dart file has a same-name
    // class/typedef; their absence is normal for structural typing.
    const dartHas = nameVariants(name).some((v) => dartDeclNames.has(v)) || wordIn(dartInfo.masked, name);
    if (IGNORED_TS_KINDS.has(info.kind)) {
      if (!dartHas) continue;
    }
    const cap = name.charAt(0).toUpperCase() + name.slice(1);
    const suffixDeclared =
      [...dartInfo.functions.keys()].some((k) => k.endsWith(cap)) ||
      [...dartInfo.classes.keys()].some((k) => k.endsWith(cap));
    const dartDeclared = nameVariants(name).some((v) => dartDeclNames.has(v)) || suffixDeclared;
    if (!dartDeclared && !dartHas) {
      if (info.kind === 'variable' || info.kind === 'object') {
        // Language/configuration data is ported as literal maps whose keys
        // carry the upstream variable names (`'keywords': [...]`).
        const asKey = new RegExp(`['\"]${name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}['\"]\\s*:`).test(dartInfo.masked);
        if (!dartHas && !asKey) push('warning', 'missing-decl', `${info.kind} ${name}`);
        continue;
      }
      push('warning', 'missing-decl', `${info.kind} ${name}`);
      continue;
    }

    // Members: map the Dart class/object by name.
    const dartMembers = dartInfo.membersOf.get(name)
      || (dartInfo.classes.has(name) ? dartInfo.membersOf.get(name) : null);
    if (info.members && info.members.size && dartMembers) {
      // Enum members and constants are frequently re-cased in Dart
      // (`ScanError.None` -> `ScanError.none`), so index them case/underscore
      // insensitively while still preferring an exact hit.
      const dartIndex = new Map();
      for (const [k, v] of dartMembers) {
        dartIndex.set(k, k);
        const lk = k.replace(/_/g, '').toLowerCase();
        if (!dartIndex.has(lk)) dartIndex.set(lk, k);
        void v;
      }
      const lookup = (k) => {
        if (dartIndex.has(k)) return dartIndex.get(k);
        const lk = k.replace(/_/g, '').toLowerCase();
        return dartIndex.has(lk) ? dartIndex.get(lk) : null;
      };
      // TS interface "brands" are nominal-typing markers with no runtime
      // meaning; Dart's structural typing has no counterpart. `Symbol.*` is
      // JS protocol plumbing (Dart uses `Iterator` / `toString`). A few
      // Set/Map method names differ between the languages as well.
      const ALIASES = {
        has: ['contains'],
        size: ['length'],
        keys: ['iterator'],
        values: ['values'],
        Null: ['nullId'],
      };
      const brandLike = (n) => /Brand$/.test(n) || n.startsWith('Symbol.');
      let matched = 0;
      for (const [mName, mInfo] of info.members) {
        if (mName === 'constructor') continue;
        if (brandLike(mName)) continue;
        if (mName === 'with' && dartMembers && [...dartMembers.keys()].some((k) => /^with[A-Z_]/.test(k))) {
          matched++;
          continue;
        }
        let dk = lookup(mName);
        if (!dk && Object.prototype.hasOwnProperty.call(ALIASES, mName)) {
          for (const alt of ALIASES[mName]) {
            dk = lookup(alt);
            if (dk) break;
          }
        }
        if (!dk) {
          // Members sometimes live in a mixin/extension or companion helper;
          // only report when the identifier never appears in the file.
          if (!wordIn(dartInfo.masked, mName)) {
            push('warning', 'missing-member', `${name}.${mName} (${mInfo.kind})`);
          }
          continue;
        }
        matched++;
        const dm = dartMembers.get(dk);
        if (mInfo.arity != null && dm && dm.arity != null && mInfo.total !== dm.total) {
          push('warning', 'arity', `${name}.${mName} ts=${mInfo.total} dart=${dm.total}`);
        }
      }
      const nonCtor = info.members.size - (info.members.has('constructor') ? 1 : 0);
      if (nonCtor >= 4 && matched < nonCtor * 0.7) {
        push('warning', 'member-count', `${name} ts=${nonCtor} dart-matched=${matched}`);
      }
    }
  }

  // Const value drift for names present on both sides.
  for (const [key, tsVal] of tsInfo.consts) {
    const dartVal = dartInfo.consts.get(key);
    if (dartVal == null) continue;
    if (normalizeConst(tsVal) !== normalizeConst(dartVal)) {
      push('error', 'const-value', `${key} ts=${tsVal} dart=${dartVal}`);
    }
  }

  if (tsInfo.lines >= 100 && dartInfo.lines < tsInfo.lines * 0.4) {
    push('warning', 'short', `dart=${dartInfo.lines} lines vs ts=${tsInfo.lines}`);
  }

  const stubHits = STUB_PATTERNS.map((re) => dartInfo.masked.match(re)).filter(Boolean).map((m) => m[0]);
  if (stubHits.length && tsInfo.lines >= 40) {
    const upstreamStub = STUB_PATTERNS.some((re) => re.test(tsInfo.text));
    if (!upstreamStub) push('warning', 'stub', `markers: ${[...new Set(stubHits)].join(', ')}`);
  }

  return findings;
}

function normalizeConst(v) {
  const s = String(v).trim();
  if (/^-?\d+(\.\d+)?$/.test(s)) return String(Number(s));
  return s;
}

/** Run the analyzer-based Dart declaration extractor in one process. */
function loadDartAst(paths) {
  if (!paths.length) return {};
  try {
    const out = execFileSync(
      DART,
      ['--packages=' + DART_PACKAGES, path.join(REPO, 'tool/ts2dart/dart_decls.dart')],
      { input: paths.join('\n') + '\n', maxBuffer: 512 * 1024 * 1024 },
    );
    return JSON.parse(out.toString());
  } catch (e) {
    if (process.env.PORT_COMPARE_PROGRESS) process.stderr.write(`dart analyzer failed: ${e.message}\n`);
    return {};
  }
}

/** Merge analyzer declarations into the regex-scanned shape. */
function mergeDartAst(info, ast) {
  if (!ast || ast.error) return info;
  info.classes = new Map(Object.keys(ast.classes || {}).map((k) => [k, { kind: 'class' }]));
  info.enums = new Map(
    Object.entries(ast.enums || {}).map(([k, v]) => [k, new Map(Object.keys(v).map((m) => [m, { kind: 'enum-member' }]))])
  );
  info.functions = new Map(
    Object.entries(ast.functions || {}).map(([k, v]) => [k, { kind: v.kind || 'function', total: v.total, required: v.required }])
  );
  info.typedefs = new Set(ast.typedefs || []);
  info.consts = new Map(Object.entries(ast.consts || {}));
  info.membersOf = new Map(
    Object.entries(ast.classes || {}).map(([k, v]) => [k, new Map(Object.entries(v.members || {}))])
  );
  return info;
}

// ------------------------------------------------------------------- run -----
const rows = readLedger().filter((r) => !FILTER || r.source.includes(FILTER) || r.dart.includes(FILTER));
const dartPaths = rows
  .filter((r) => r.status !== 'pending' && !r.source.endsWith('.d.ts') && !r.source.endsWith('.test.ts'))
  .map((r) => path.join(REPO, r.dart))
  .filter((p) => fs.existsSync(p));
const astMap = loadDartAst([...new Set(dartPaths)]);
const report = [];
let scanned = 0;
let skipped = 0;
const counts = {};

for (const row of rows) {
  if (row.status === 'pending') { skipped++; continue; }
  if (row.source.endsWith('.d.ts') || row.source.endsWith('.test.ts')) { skipped++; continue; }
  const dartPath = path.join(REPO, row.dart);
  if (!fs.existsSync(dartPath)) { skipped++; continue; }
  const tsPath = [path.join(UPSTREAM, row.source), path.join(UPSTREAM2, row.source)].find((p) => fs.existsSync(p));
  if (!tsPath) { skipped++; continue; }
  scanned++;
  if (process.env.PORT_COMPARE_PROGRESS) process.stderr.write(`[${scanned}] ${row.source}\n`);
  let findings = [];
  try {
    const t0 = Date.now();
    const tsInfo = extractTs(tsPath);
    const t1 = Date.now();
    if (process.env.PORT_COMPARE_PROGRESS) process.stderr.write(`    ts done ${t1 - t0}ms\n`);
    const dartInfo = mergeDartAst(extractDart(dartPath), astMap[dartPath]);
    if (process.env.PORT_COMPARE_PROGRESS) process.stderr.write(`    dart done\n`);
    const t2 = Date.now();
    findings = compare(row, tsInfo, dartInfo);
    if (process.env.PORT_COMPARE_PROGRESS) process.stderr.write(`    ts=${t1 - t0}ms dart=${t2 - t1}ms cmp=${Date.now() - t2}ms\n`);
  } catch (e) {
    findings = [{ sev: 'error', kind: 'scanner', detail: String(e.message || e) }];
  }
  for (const f of findings) counts[f.kind] = (counts[f.kind] || 0) + 1;
  if (findings.length) {
    report.push({ row: row.row, layer: row.layer, source: row.source, dart: row.dart, status: row.status, findings });
  }
}

report.sort((a, b) => {
  const ea = a.findings.filter((f) => f.sev === 'error').length;
  const eb = b.findings.filter((f) => f.sev === 'error').length;
  if (ea !== eb) return eb - ea;
  return a.row - b.row;
});

let newFindings = [];
if (baseline && baseline.files) {
  const before = new Set();
  for (const f of baseline.files) for (const x of f.findings) before.add(findingKey({ source: f.source, ...x }));
  for (const f of report) for (const x of f.findings) if (!before.has(findingKey({ source: f.source, ...x }))) newFindings.push({ source: f.source, ...x });
}

const payload = {
  generatedAt: new Date().toISOString(),
  upstream: { vscode: UPSTREAM, monaco: UPSTREAM2 },
  scanned,
  skipped,
  filesWithFindings: report.length,
  counts,
  newFindings,
  files: report,
};
fs.mkdirSync(path.dirname(OUT), { recursive: true });
fs.writeFileSync(OUT, JSON.stringify(payload, null, 2) + '\n');

if (JSON_OUT) {
  console.log(JSON.stringify(payload, null, 2));
} else {
  const errorCount = report.reduce((n, r) => n + r.findings.filter((f) => f.sev === 'error').length, 0);
  const warningCount = report.reduce((n, r) => n + r.findings.filter((f) => f.sev === 'warning').length, 0);
  console.log('Port comparison');
  console.log(`  scanned files      : ${scanned} (skipped pending/missing: ${skipped})`);
  console.log(`  files w/ findings  : ${report.length}`);
  console.log(`  errors / warnings  : ${errorCount} / ${warningCount}`);
  console.log(`  by kind            : ${Object.entries(counts).map(([k, v]) => `${k}=${v}`).join(', ') || 'none'}`);
  if (baseline) console.log(`  new vs baseline    : ${newFindings.length}`);
  const shown = LIMIT > 0 ? report.slice(0, LIMIT) : report;
  for (const f of shown) {
    const errs = f.findings.filter((x) => x.sev === 'error');
    const warns = f.findings.filter((x) => x.sev === 'warning');
    if (ERRORS_ONLY && errs.length === 0) continue;
    console.log(`\n  [${f.row}] ${f.source} -> ${f.dart}${errs.length ? '' : '  (warnings only)'}`);
    for (const x of errs.slice(0, 12)) console.log(`    ERROR   ${x.kind}: ${x.detail}`);
    if (!ERRORS_ONLY) for (const x of warns.slice(0, 12)) console.log(`    WARN    ${x.kind}: ${x.detail}`);
    const extra = errs.length + warns.length - 24;
    if (extra > 0) console.log(`    ... and ${extra} more`);
  }
  console.log(`\n  report: ${path.relative(REPO, OUT)}`);
  console.log(`  result: ${errorCount === 0 ? 'OK' : 'FINDINGS'}`);
}

const strictFail =
  STRICT &&
  (report.some((r) => r.findings.some((f) => f.sev === 'error')) || (FAIL_ON_NEW && newFindings.length > 0));
process.exit(strictFail ? 1 : 0);