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

console.log(JSON.stringify(c, null, 2));
