#!/usr/bin/env node
/* Computes JS-runtime semantics for curated helper cases (no TS needed).
 * Output: JSON consumed by test/monaco_flutter_js_semantics_test.dart. */
const c = {};
const clamp = (v, min, max) => Math.min(Math.max(v, min), max);
c.clamp_hi = clamp(5, 0, 10);
c.clamp_lo = clamp(-5, 0, 10);
c.clamp_inverted = clamp(5, 10, 0); // JS Math.min(Math.max(5,10),0) = 0
const rot = (index, modulo) => (modulo + (index % modulo)) % modulo;
c.rot_neg = rot(-1, 5);
c.rot_pos = rot(7, 5);
function formatTokenCount(count) {
  if (count >= 1000000) {
    const value = count / 1000000;
    const floored = Math.floor(value * 10) / 10;
    return floored % 1 === 0 ? floored.toFixed(0) + 'M' : floored.toFixed(1) + 'M';
  } else if (count > 900000) return '1M';
  else if (count >= 1000) return Math.round(count / 1000) + 'K';
  return String(count);
}
c.format_1000 = formatTokenCount(1000);
c.format_1500 = formatTokenCount(1500);
c.format_999999 = formatTokenCount(999999);
c.format_1000000 = formatTokenCount(1000000);
c.format_1250000 = formatTokenCount(1250000);

const Ellipsis = '\u2026';
const substr = (s, start, length) => {
  const len = s.length;
  let from = start < 0 ? len + start : start;
  if (from < 0) from = 0;
  if (from > len) return '';
  const end = length == null ? len : (length < 0 ? from : Math.min(from + length, len));
  return s.substring(from, end);
};
const truncate = (v, max, suffix = Ellipsis) =>
  v.length <= max ? v : substr(v, 0, max) + suffix;
function truncateMiddle(value, maxLength, suffix = Ellipsis) {
  if (value.length <= maxLength) return value;
  let prefixLength = Math.floor(Math.ceil(maxLength / 2) - suffix.length / 2);
  const suffixLength = Math.ceil(Math.floor(maxLength / 2) - suffix.length / 2);
  let suffixStart = value.length - suffixLength;
  const codeAt = (s, i) => (i >= 0 && i < s.length ? s.charCodeAt(i) : NaN);
  const hi = (x) => x >= 0xD800 && x <= 0xDBFF;
  const lo = (x) => x >= 0xDC00 && x <= 0xDFFF;
  if (hi(codeAt(value, prefixLength - 1)) && lo(codeAt(value, prefixLength))) prefixLength--;
  if (hi(codeAt(value, suffixStart - 1)) && lo(codeAt(value, suffixStart))) suffixStart++;
  return value.substring(0, prefixLength) + suffix + value.substring(suffixStart);
}
const count = (v, sub) => { let r = 0, i = v.indexOf(sub); while (i !== -1) { r++; i = v.indexOf(sub, i + sub.length); } return r; };
const ltrim = (h, n) => { if (!h || !n) return h; let o = 0; while (o + n.length <= h.length && h.startsWith(n, o)) o += n.length; return h.substring(o); };
const rtrim = (h, n) => { if (!h || !n) return h; let o = h.length; while (o > 0 && h.slice(0, o).endsWith(n)) o -= n.length; return h.substring(0, o); };
const trim = (h, n = ' ') => rtrim(ltrim(h, n), n);
const splitLines = (s) => s.split(/\r\n|\r|\n/);
function splitLinesIncludeSeparators(str) {
  const parts = str.split(/(\r\n|\r|\n)/);
  const out = [];
  for (let i = 0; i < Math.ceil(parts.length / 2); i++) {
    const a = parts[2 * i];
    const b = 2 * i + 1 < parts.length ? parts[2 * i + 1] : '';
    out.push(a + b);
  }
  return out;
}
const firstNonWs = (s) => { for (let i = 0; i < s.length; i++) { const ch = s.charCodeAt(i); if (ch !== 32 && ch !== 9) return i; } return -1; };
const leadingWs = (s, start = 0, end = s.length) => { for (let i = start; i < end; i++) { const ch = s.charCodeAt(i); if (ch !== 32 && ch !== 9) return s.substring(start, i); } return s.substring(start, end); };
const lastNonWs = (s, start = s.length - 1) => { for (let i = start; i >= 0; i--) { const ch = s.charCodeAt(i); if (ch !== 32 && ch !== 9) return i; } return -1; };
const indentLen = (s) => { const i = firstNonWs(s); return i === -1 ? s.length : i; };
const escape = (html) => html.replace(/[<>&]/g, (m) => ({ '<': '&lt;', '>': '&gt;', '&': '&amp;' }[m]));
const escapeRe = (v) => v.replace(/[\\{}*+?|^$.[\]()]/g, (m) => '\\' + m);
const simple2re = (p) => p.replace(/[\-\\{}+?|^$.,[\]()#\s]/g, (m) => '\\' + m).replace(/\*/g, '.*');
const joinStrings = (items, sep) => items.filter((x) => x != null && x !== false).map(String).join(sep);

c.count = count('aaaa', 'aa');
c.truncate = truncate('hello world', 5);
c.truncateMiddle = truncateMiddle('abcdefghij', 7);
c.ltrim_multi = ltrim('abcabcX', 'abc');
c.rtrim_multi = rtrim('Xabcabc', 'abc');
c.trim_multi = trim('xxhelloxx', 'xx');
c.splitLines = splitLines('a\r\nb\rc\nd');
c.splitSep = splitLinesIncludeSeparators('a\nb\n');
c.firstNonWs = firstNonWs(' \t x');
c.leadingWs = leadingWs(' \t x');
c.lastNonWs = lastNonWs('x  ');
c.indentLength = indentLen(' \t');
c.escape = escape('<a & b>');
c.escapeRegExp = escapeRe('a+b*c?');
c.convertSimple = simple2re('foo*bar.baz');
c.joinStrings = joinStrings([1, null, 'a', false, 0], ',');


// --- arrays / maps / collections ---
const a = {};
const range = (fromOrTo, to) => {
  const from = to === undefined ? 0 : fromOrTo;
  const end = to === undefined ? fromOrTo : to;
  const res = [];
  if (from <= end) { for (let i = from; i < end; i++) res.push(i); }
  else { for (let i = from; i > end; i--) res.push(i); }
  return res;
};
const binarySearch2 = (length, compareToKey) => {
  let low = 0, high = length - 1;
  while (low <= high) {
    const mid = Math.trunc((low + high) / 2);
    const comp = compareToKey(mid);
    if (comp < 0) low = mid + 1;
    else if (comp > 0) high = mid - 1;
    else return mid;
  }
  return -(low + 1);
};
const move = (arr, from, to) => { const [v] = arr.splice(from, 1); arr.splice(to, 0, v); };
const distinct = (arr, keyFn = (x) => x) => {
  const seen = new Set();
  return arr.filter((e) => { const k = keyFn(e); if (seen.has(k)) return false; seen.add(k); return true; });
};
const uniqueFilterKeys = (arr, keyFn) => {
  const seen = new Set();
  return arr.filter((e) => { const k = keyFn(e); if (seen.has(k)) return false; seen.add(k); return true; });
};
const sum = (arr) => arr.reduce((x, y) => x + y, 0);
const isFalsyOrEmpty = (o) => !Array.isArray(o) || o.length === 0;
const commonPrefixLength = (one, other, eq = (x, y) => x === y) => {
  let r = 0;
  for (let i = 0; i < Math.min(one.length, other.length) && eq(one[i], other[i]); i++) r++;
  return r;
};
a.range3 = range(3);
a.range2_5 = range(2, 5);
a.range5_2 = range(5, 2);
a.binary_found = binarySearch2(5, (i) => [1, 3, 5, 7, 9][i] - 7);
a.binary_missing = binarySearch2(5, (i) => [1, 3, 5, 7, 9][i] - 4);
const moved = ['a', 'b', 'c']; move(moved, 0, 2); a.move = moved;
a.distinct = distinct([1, 2, 1, 3, 2]);
a.uniqueFilter = uniqueFilterKeys([1, 2, 3, 4, 5], (x) => x % 2);
a.sum = sum([1, 2, 3]);
a.sumEmpty = sum([]);
a.falsyNull = isFalsyOrEmpty(null);
a.falsyEmpty = isFalsyOrEmpty([]);
a.falsyNonEmpty = isFalsyOrEmpty([1]);
a.commonPrefix = commonPrefixLength([1, 2, 3], [1, 2, 4]);

const getOrSet = (m, k, v) => {
  let r = m[k];
  if (r == null) { r = v; m[k] = v; }
  return r;
};
a.getOrSet_existing = getOrSet({ a: 0 }, 'a', 5);
const gm = {}; a.getOrSet_missing = getOrSet(gm, 'x', 7);
a.getOrSet_mapAfter = gm;
const mapToString = (m) => `Map(${m.size}) {${[...m.entries()].map(([k, v]) => `${k} => ${v}`).join(', ')}}`;
const setToString = (s) => `Set(${s.size}) {${[...s].map(String).join(', ')}}`;
a.mapToString = mapToString(new Map([['a', 1], ['b', true]]));
a.setToString = setToString(new Set(['x', 2]));
const mapsStrictEqualIgnoreOrder = (x, y) => {
  if (x === y) return true;
  const kx = Object.keys(x), ky = Object.keys(y);
  if (kx.length !== ky.length) return false;
  return kx.every((k) => Object.prototype.hasOwnProperty.call(y, k) && y[k] === x[k]);
};
a.mapEqualOrder = mapsStrictEqualIgnoreOrder({ a: 1, b: 2 }, { b: 2, a: 1 });
a.mapNotEqual = mapsStrictEqualIgnoreOrder({ a: 1 }, { a: 2 });
const equalSets = (x, y) => {
  if (x === y) return true;
  if (x.size !== y.size) return false;
  for (const v of x) if (!y.has(v)) return false;
  return true;
};
a.setsEqual = equalSets(new Set([1, 2]), new Set([2, 1]));
a.setsNotEqual = equalSets(new Set([1]), new Set([2]));
const intersection = (setA, setB) => { const r = new Set(); for (const e of setB) if (setA.has(e)) r.add(e); return [...r]; };
a.intersection = intersection(new Set([1, 2, 3]), [3, 2, 4]);

console.log(JSON.stringify({ ...c, arrays: a }, null, 2));

