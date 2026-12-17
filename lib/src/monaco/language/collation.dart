// Approximation of `Intl.Collator` for `SortLinesCommand`.
//
// Upstream `src/vs/editor/contrib/linesOperations/browser/sortLinesCommand.ts`
// sorts lines with a single `Intl.Collator` created with the host's default
// options (`usage: 'sort'`, `sensitivity: 'variant'`, `caseFirst: 'false'`,
// `numeric: false`, `ignorePunctuation: false`). Dart's core libraries do not
// ship ICU collation data, so this file ports the observable behaviour for the
// text that line sorting realistically encounters:
//
//  * ASCII (letters, digits, punctuation, whitespace), Latin-1 and Latin
//    Extended-A, plus common punctuation/currency/math symbols;
//  * lowercase before uppercase at the tertiary level, accents at the secondary
//    level and base letters at the primary level (the `en-US` / root defaults);
//  * prefix ordering ("a" < "a!"), lexicographic digits ("a10" < "a2", i.e.
//    `numeric: false`), punctuation/quotes ordering, the common Latin
//    ligatures (`æ`, `œ`, `ß`, `ĳ`, `ﬀ`, ...), and canonical equivalence
//    between precomposed accented letters and base + combining mark;
//  * the common `sensitivity` (`base`, `accent`, `case`, `variant`) and
//    `caseFirst` (`false`/`lower`/`upper`) options.
//
// Deliberate limits (documented in the task report):
//  * Upstream calls `Intl.Collator()` with no locale, so sorting follows the
//    host/browser locale (the repo's Playwright browser on this machine
//    resolves to `zh-CN` with pinyin collation, where accented letters sort
//    before their base letter). This port is fixed to the `en-US` / root
//    ordering captured from Node's `Intl.Collator`; other locales (e.g.
//    Swedish `ä`/`ö` after `z`, Spanish `ñ`, German phonebook `ä` = `ae`,
//    `zh-CN` pinyin) are not provided.
//  * `numeric`, `ignorePunctuation`, `usage: 'search'` and collation for
//    non-Latin scripts are not implemented. Non-Latin code points are ordered
//    by code point after the Latin/symbol repertoire (with Greek and Cyrillic
//    upper/lower case folding), which matches ICU's script order for common
//    cases (Latin < Greek < Cyrillic < Hebrew < Arabic < ... < Hiragana < CJK
//    < Hangul) and ICU's code-point order within CJK ideographs, but not the
//    full DUCET.
//  * A few Latin Extended-A characters outside the generated table (e.g.
//    `ŉ`, `ǰ`, `ƀ`) fall through to the code-point fallback.
//
// The tables below were generated from Node v26.11.1 (ICU) `Intl.Collator`
// with `locale: 'en-US'`; see `test/monaco/language/collation_test.dart` for
// the differential corpus captured from the same runtime.
//
// `_primary` values: 1..N follow ICU's primary order (soft hyphen, tab, spaces,
// punctuation, symbols, currency, digits, letters...). Value 0 is reserved for
// combining marks / ignorable elements. `_secondary` weights mirror ICU's
// accent ordering (acute < grave < breve < circumflex < caron < ring <
// diaeresis < double acute < tilde < dot above < cedilla < ogonek < macron
// < stroke ...); 1 marks a ligature expansion. `_tertiary` encodes case:
// 0 = caseless, 1 = lowercase, 2 = uppercase.

/// Mirrors `Intl.Collator`'s `sensitivity` option.
enum MonacoCollationSensitivity {
  /// Compare base letters only (accents and case ignored).
  base,

  /// Compare base letters and accents, ignoring case.
  accent,

  /// Compare base letters and case, ignoring accents (`sensitivity: 'case'`).
  caseSensitivity,

  /// Compare base letters, accents and case (the `Intl.Collator` default).
  variant,
}

/// Mirrors `Intl.Collator`'s `caseFirst` option for the `en-US` defaults.
enum MonacoCaseFirst {
  /// `caseFirst: 'false'` — locale default (lowercase first for `en-US`).
  localeDefault,

  /// `caseFirst: 'upper'` — uppercase sorts before lowercase.
  upper,

  /// `caseFirst: 'lower'` — lowercase sorts before uppercase.
  lower,
}

/// `SortLinesCommand`'s `Intl.Collator().compare` approximation.
///
/// The default instance reproduces Node's
/// `new Intl.Collator()` (`en-US`, `sensitivity: 'variant'`,
/// `caseFirst: 'false'`, non-numeric, punctuation-significant).
class MonacoCollator {
  const MonacoCollator({
    this.sensitivity = MonacoCollationSensitivity.variant,
    this.caseFirst = MonacoCaseFirst.localeDefault,
  });

  final MonacoCollationSensitivity sensitivity;
  final MonacoCaseFirst caseFirst;

  int compare(String a, String b) {
    if (a == b) return 0;
    final _CollationKeys ka = _keys(a);
    final _CollationKeys kb = _keys(b);
    int result = _compareIntLists(ka.primary, kb.primary);
    if (result != 0) return result;
    if (sensitivity == MonacoCollationSensitivity.accent ||
        sensitivity == MonacoCollationSensitivity.variant) {
      result = _compareIntLists(ka.secondary, kb.secondary);
      if (result != 0) return result;
    }
    if (sensitivity == MonacoCollationSensitivity.variant ||
        sensitivity == MonacoCollationSensitivity.caseSensitivity) {
      result = _compareIntLists(ka.tertiary, kb.tertiary);
      if (result != 0) return result;
    }
    return 0;
  }

  _CollationKeys _keys(String value) {
    final List<int> primary = <int>[];
    final List<int> secondary = <int>[];
    final List<int> tertiary = <int>[];
    for (final int codePoint in value.runes) {
      for (final _CollationElement element in _elementsFor(codePoint)) {
        secondary.add(element.secondary);
        if (element.primary > 0) {
          primary.add(element.primary);
          tertiary.add(_mapTertiary(element.tertiary));
        }
      }
    }
    return _CollationKeys(primary, secondary, tertiary);
  }

  int _mapTertiary(int value) {
    if (caseFirst != MonacoCaseFirst.upper) return value;
    if (value == 1) return 2;
    if (value == 2) return 1;
    return 0;
  }

  static int _compareIntLists(List<int> a, List<int> b) {
    final int common = a.length < b.length ? a.length : b.length;
    for (int i = 0; i < common; i++) {
      if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    if (a.length == b.length) return 0;
    return a.length < b.length ? -1 : 1;
  }

  List<_CollationElement> _elementsFor(int codePoint) {
    final List<int>? decomposition = _decompositions[codePoint];
    if (decomposition != null) {
      final int base = decomposition[0];
      final List<_CollationElement> elements = <_CollationElement>[
        _CollationElement(_primaryFor(base), 0, _tertiaryForCode(base)),
      ];
      for (int i = 1; i < decomposition.length; i++) {
        elements.add(
          _CollationElement(0, _markWeightFor(decomposition[i]), 0),
        );
      }
      return elements;
    }
    final List<int>? expansion = _expansions[codePoint];
    if (expansion != null) {
      final List<_CollationElement> elements = <_CollationElement>[];
      for (int i = 0; i < expansion.length; i++) {
        final int code = expansion[i];
        elements.add(
          _CollationElement(
            _primaryFor(code),
            i == expansion.length - 1 ? 1 : 0,
            _tertiaryForCode(code),
          ),
        );
      }
      return elements;
    }
    final List<int>? tied = _tied[codePoint];
    if (tied != null) {
      return <_CollationElement>[
        _CollationElement(
          _primaryFor(tied[0]),
          tied[1],
          _tertiaryForCode(tied[0]),
        ),
      ];
    }
    final int? markWeight = _markWeights[codePoint];
    if (markWeight != null) {
      return <_CollationElement>[_CollationElement(0, markWeight, 0)];
    }
    if (codePoint >= 0x300 && codePoint <= 0x36F) {
      return <_CollationElement>[
        _CollationElement(0, 100 + codePoint - 0x300, 0),
      ];
    }
    final int? primary = _rootPrimary[codePoint];
    if (primary != null) {
      return <_CollationElement>[
        _CollationElement(primary, 0, _tertiaryForRoot(codePoint)),
      ];
    }
    return <_CollationElement>[_fallbackElement(codePoint)];
  }

  static int _primaryFor(int codePoint) => _rootPrimary[codePoint] ?? 1000 + codePoint;

  static int _markWeightFor(int mark) =>
      _markWeights[mark] ?? 100 + (mark - 0x300);

  /// Case weight for an alphabetical code point (lowercase 1, uppercase 2).
  static int _tertiaryForCode(int codePoint) {
    if (codePoint >= 0x41 && codePoint <= 0x5A) return 2;
    if (codePoint >= 0x61 && codePoint <= 0x7A) return 1;
    return _tertiaryForRoot(codePoint);
  }

  static int _tertiaryForRoot(int codePoint) {
    if (codePoint >= 0x41 && codePoint <= 0x5A) return 2;
    if (codePoint >= 0x61 && codePoint <= 0x7A) return 1;
    switch (codePoint) {
      // Characters in the generated root table that are cased letters without
      // a simple Latin base (ŋ Ŋ ŧ Ŧ þ Þ ĸ).
      case 0x14A: // Ŋ
      case 0x166: // Ŧ
      case 0xDE: // Þ
        return 2;
      case 0x14B: // ŋ
      case 0x167: // ŧ
      case 0xFE: // þ
      case 0x138: // ĸ
        return 1;
    }
    return 0;
  }

  static _CollationElement _fallbackElement(int codePoint) {
    // Greek uppercase/lowercase.
    if (codePoint >= 0x391 && codePoint <= 0x3A9 && codePoint != 0x3A2) {
      return _CollationElement(
        1000 + codePoint + 0x20,
        0,
        2,
      );
    }
    if (codePoint >= 0x3B1 && codePoint <= 0x3C9) {
      return _CollationElement(1000 + codePoint, 0, 1);
    }
    // Cyrillic uppercase/lowercase.
    if (codePoint >= 0x410 && codePoint <= 0x42F) {
      return _CollationElement(1000 + codePoint + 0x20, 0, 2);
    }
    if (codePoint >= 0x430 && codePoint <= 0x44F) {
      return _CollationElement(1000 + codePoint, 0, 1);
    }
    return _CollationElement(1000 + codePoint, 0, 0);
  }

  static const Map<int, int> _rootPrimary = <int, int>{
    0xAD: 1, 0x9: 2, 0x20: 3, 0xA0: 3, 0x2000: 3, 0x2001: 3,
    0x2002: 3, 0x2003: 3, 0x2004: 3, 0x2005: 3, 0x2006: 3, 0x2007: 3,
    0x2008: 3, 0x2009: 3, 0x200A: 3, 0x202F: 3, 0x205F: 3, 0x3000: 3,
    0x5F: 4, 0x2D: 5, 0x2010: 6, 0x2011: 6, 0x2012: 7, 0x2013: 8,
    0x2014: 9, 0x2015: 10, 0x2C: 11, 0x3B: 12, 0x3A: 13, 0x21: 14,
    0xA1: 15, 0x3F: 16, 0xBF: 17, 0x2E: 18, 0x2026: 19, 0xB7: 20,
    0x27: 21, 0x2018: 21, 0x2019: 21, 0x201A: 21, 0x2039: 22, 0x203A: 23,
    0x22: 24, 0x201C: 24, 0x201D: 24, 0x201E: 24, 0xAB: 25, 0xBB: 26,
    0x28: 27, 0x29: 28, 0x5B: 29, 0x5D: 30, 0x7B: 31, 0x7D: 32,
    0xA7: 33, 0xB6: 34, 0x40: 35, 0x2A: 36, 0x2F: 37, 0x5C: 38,
    0x26: 39, 0x23: 40, 0x25: 41, 0x2030: 42, 0x2020: 43, 0x2021: 44,
    0x2022: 45, 0x2032: 46, 0x2033: 47, 0x60: 48, 0xB4: 49, 0x5E: 50,
    0xAF: 51, 0xA8: 52, 0xB8: 53, 0xB0: 54, 0xA9: 55, 0xAE: 56,
    0x2190: 57, 0x2192: 58, 0x2191: 59, 0x2193: 60, 0x2B: 61, 0xB1: 62,
    0xF7: 63, 0xD7: 64, 0x3C: 65, 0x3D: 66, 0x3E: 67, 0xAC: 68,
    0x7C: 69, 0xA6: 70, 0x7E: 71, 0x2212: 72, 0xA4: 73, 0xA2: 74,
    0x24: 75, 0xA3: 76, 0xA5: 77, 0x20AC: 78, 0x30: 79, 0x31: 80,
    0xB9: 80, 0xBD: 81, 0xBC: 82, 0x32: 83, 0xB2: 83, 0x33: 84,
    0xB3: 84, 0xBE: 85, 0x34: 86, 0x35: 87, 0x36: 88, 0x37: 89,
    0x38: 90, 0x39: 91, 0x41: 92, 0x61: 92, 0xAA: 92, 0x42: 93,
    0x62: 93, 0x43: 94, 0x63: 94, 0x44: 95, 0x64: 95, 0x45: 96,
    0x65: 96, 0x46: 97, 0x66: 97, 0x47: 98, 0x67: 98, 0x48: 99,
    0x68: 99, 0x49: 100, 0x69: 100, 0x4A: 101, 0x6A: 101, 0x4B: 102,
    0x6B: 102, 0x4C: 103, 0x6C: 103, 0x4D: 104, 0x6D: 104, 0x4E: 105,
    0x6E: 105, 0x14A: 106, 0x14B: 106, 0x4F: 107, 0x6F: 107, 0xBA: 107,
    0x50: 108, 0x70: 108, 0x51: 109, 0x71: 109, 0x138: 110, 0x52: 111,
    0x72: 111, 0x53: 112, 0x73: 112, 0x54: 113, 0x74: 113, 0x2122: 114,
    0x166: 115, 0x167: 115, 0x55: 116, 0x75: 116, 0x56: 117, 0x76: 117,
    0x57: 118, 0x77: 118, 0x58: 119, 0x78: 119, 0x59: 120, 0x79: 120,
    0x5A: 121, 0x7A: 121, 0xDE: 122, 0xFE: 122, 0x149: 123, 0xB5: 124,
  };

  static const Map<int, List<int>> _decompositions = <int, List<int>>{
    0xC0: <int>[0x41, 0x300], 0xC1: <int>[0x41, 0x301], 0xC2: <int>[0x41, 0x302],
    0xC3: <int>[0x41, 0x303], 0xC4: <int>[0x41, 0x308], 0xC5: <int>[0x41, 0x30A],
    0xC7: <int>[0x43, 0x327], 0xC8: <int>[0x45, 0x300], 0xC9: <int>[0x45, 0x301],
    0xCA: <int>[0x45, 0x302], 0xCB: <int>[0x45, 0x308], 0xCC: <int>[0x49, 0x300],
    0xCD: <int>[0x49, 0x301], 0xCE: <int>[0x49, 0x302], 0xCF: <int>[0x49, 0x308],
    0xD1: <int>[0x4E, 0x303], 0xD2: <int>[0x4F, 0x300], 0xD3: <int>[0x4F, 0x301],
    0xD4: <int>[0x4F, 0x302], 0xD5: <int>[0x4F, 0x303], 0xD6: <int>[0x4F, 0x308],
    0xD9: <int>[0x55, 0x300], 0xDA: <int>[0x55, 0x301], 0xDB: <int>[0x55, 0x302],
    0xDC: <int>[0x55, 0x308], 0xDD: <int>[0x59, 0x301], 0xE0: <int>[0x61, 0x300],
    0xE1: <int>[0x61, 0x301], 0xE2: <int>[0x61, 0x302], 0xE3: <int>[0x61, 0x303],
    0xE4: <int>[0x61, 0x308], 0xE5: <int>[0x61, 0x30A], 0xE7: <int>[0x63, 0x327],
    0xE8: <int>[0x65, 0x300], 0xE9: <int>[0x65, 0x301], 0xEA: <int>[0x65, 0x302],
    0xEB: <int>[0x65, 0x308], 0xEC: <int>[0x69, 0x300], 0xED: <int>[0x69, 0x301],
    0xEE: <int>[0x69, 0x302], 0xEF: <int>[0x69, 0x308], 0xF1: <int>[0x6E, 0x303],
    0xF2: <int>[0x6F, 0x300], 0xF3: <int>[0x6F, 0x301], 0xF4: <int>[0x6F, 0x302],
    0xF5: <int>[0x6F, 0x303], 0xF6: <int>[0x6F, 0x308], 0xF9: <int>[0x75, 0x300],
    0xFA: <int>[0x75, 0x301], 0xFB: <int>[0x75, 0x302], 0xFC: <int>[0x75, 0x308],
    0xFD: <int>[0x79, 0x301], 0xFF: <int>[0x79, 0x308], 0x100: <int>[0x41, 0x304],
    0x101: <int>[0x61, 0x304], 0x102: <int>[0x41, 0x306], 0x103: <int>[0x61, 0x306],
    0x104: <int>[0x41, 0x328], 0x105: <int>[0x61, 0x328], 0x106: <int>[0x43, 0x301],
    0x107: <int>[0x63, 0x301], 0x108: <int>[0x43, 0x302], 0x109: <int>[0x63, 0x302],
    0x10A: <int>[0x43, 0x307], 0x10B: <int>[0x63, 0x307], 0x10C: <int>[0x43, 0x30C],
    0x10D: <int>[0x63, 0x30C], 0x10E: <int>[0x44, 0x30C], 0x10F: <int>[0x64, 0x30C],
    0x112: <int>[0x45, 0x304], 0x113: <int>[0x65, 0x304], 0x114: <int>[0x45, 0x306],
    0x115: <int>[0x65, 0x306], 0x116: <int>[0x45, 0x307], 0x117: <int>[0x65, 0x307],
    0x118: <int>[0x45, 0x328], 0x119: <int>[0x65, 0x328], 0x11A: <int>[0x45, 0x30C],
    0x11B: <int>[0x65, 0x30C], 0x11C: <int>[0x47, 0x302], 0x11D: <int>[0x67, 0x302],
    0x11E: <int>[0x47, 0x306], 0x11F: <int>[0x67, 0x306], 0x120: <int>[0x47, 0x307],
    0x121: <int>[0x67, 0x307], 0x122: <int>[0x47, 0x327], 0x123: <int>[0x67, 0x327],
    0x124: <int>[0x48, 0x302], 0x125: <int>[0x68, 0x302], 0x128: <int>[0x49, 0x303],
    0x129: <int>[0x69, 0x303], 0x12A: <int>[0x49, 0x304], 0x12B: <int>[0x69, 0x304],
    0x12C: <int>[0x49, 0x306], 0x12D: <int>[0x69, 0x306], 0x12E: <int>[0x49, 0x328],
    0x12F: <int>[0x69, 0x328], 0x130: <int>[0x49, 0x307], 0x134: <int>[0x4A, 0x302],
    0x135: <int>[0x6A, 0x302], 0x136: <int>[0x4B, 0x327], 0x137: <int>[0x6B, 0x327],
    0x139: <int>[0x4C, 0x301], 0x13A: <int>[0x6C, 0x301], 0x13B: <int>[0x4C, 0x327],
    0x13C: <int>[0x6C, 0x327], 0x13D: <int>[0x4C, 0x30C], 0x13E: <int>[0x6C, 0x30C],
    0x143: <int>[0x4E, 0x301], 0x144: <int>[0x6E, 0x301], 0x145: <int>[0x4E, 0x327],
    0x146: <int>[0x6E, 0x327], 0x147: <int>[0x4E, 0x30C], 0x148: <int>[0x6E, 0x30C],
    0x14C: <int>[0x4F, 0x304], 0x14D: <int>[0x6F, 0x304], 0x14E: <int>[0x4F, 0x306],
    0x14F: <int>[0x6F, 0x306], 0x150: <int>[0x4F, 0x30B], 0x151: <int>[0x6F, 0x30B],
    0x154: <int>[0x52, 0x301], 0x155: <int>[0x72, 0x301], 0x156: <int>[0x52, 0x327],
    0x157: <int>[0x72, 0x327], 0x158: <int>[0x52, 0x30C], 0x159: <int>[0x72, 0x30C],
    0x15A: <int>[0x53, 0x301], 0x15B: <int>[0x73, 0x301], 0x15C: <int>[0x53, 0x302],
    0x15D: <int>[0x73, 0x302], 0x15E: <int>[0x53, 0x327], 0x15F: <int>[0x73, 0x327],
    0x160: <int>[0x53, 0x30C], 0x161: <int>[0x73, 0x30C], 0x162: <int>[0x54, 0x327],
    0x163: <int>[0x74, 0x327], 0x164: <int>[0x54, 0x30C], 0x165: <int>[0x74, 0x30C],
    0x168: <int>[0x55, 0x303], 0x169: <int>[0x75, 0x303], 0x16A: <int>[0x55, 0x304],
    0x16B: <int>[0x75, 0x304], 0x16C: <int>[0x55, 0x306], 0x16D: <int>[0x75, 0x306],
    0x16E: <int>[0x55, 0x30A], 0x16F: <int>[0x75, 0x30A], 0x170: <int>[0x55, 0x30B],
    0x171: <int>[0x75, 0x30B], 0x172: <int>[0x55, 0x328], 0x173: <int>[0x75, 0x328],
    0x174: <int>[0x57, 0x302], 0x175: <int>[0x77, 0x302], 0x176: <int>[0x59, 0x302],
    0x177: <int>[0x79, 0x302], 0x178: <int>[0x59, 0x308], 0x179: <int>[0x5A, 0x301],
    0x17A: <int>[0x7A, 0x301], 0x17B: <int>[0x5A, 0x307], 0x17C: <int>[0x7A, 0x307],
    0x17D: <int>[0x5A, 0x30C], 0x17E: <int>[0x7A, 0x30C],
  };

  static const Map<int, List<int>> _expansions = <int, List<int>>{
    0xC6: <int>[0x41, 0x45],
    0xDF: <int>[0x73, 0x73],
    0xE6: <int>[0x61, 0x65],
    0x132: <int>[0x49, 0x4A],
    0x133: <int>[0x69, 0x6A],
    0x152: <int>[0x4F, 0x45],
    0x153: <int>[0x6F, 0x65],
    0x1C4: <int>[0x44, 0x5A],
    0x1C5: <int>[0x44, 0x7A],
    0x1C6: <int>[0x64, 0x7A],
    0x1C7: <int>[0x4C, 0x4A],
    0x1C8: <int>[0x4C, 0x6A],
    0x1C9: <int>[0x6C, 0x6A],
    0x1CA: <int>[0x4E, 0x4A],
    0x1CB: <int>[0x4E, 0x6A],
    0x1CC: <int>[0x6E, 0x6A],
    0x1E9E: <int>[0x53, 0x53],
    0xFB00: <int>[0x66, 0x66],
    0xFB01: <int>[0x66, 0x69],
    0xFB02: <int>[0x66, 0x6C],
    0xFB03: <int>[0x66, 0x66, 0x69],
    0xFB04: <int>[0x66, 0x66, 0x6C],
    0xFB05: <int>[0x73, 0x74],
    0xFB06: <int>[0x73, 0x74],
  };

  static const Map<int, List<int>> _tied = <int, List<int>>{
    0xD0: <int>[0x44, 31], 0xD8: <int>[0x4F, 25], 0xF0: <int>[0x64, 31],
    0xF8: <int>[0x6F, 25], 0x110: <int>[0x44, 30], 0x111: <int>[0x64, 30],
    0x126: <int>[0x48, 30], 0x127: <int>[0x68, 30], 0x131: <int>[0x69, 30],
    0x13F: <int>[0x4C, 31], 0x140: <int>[0x6C, 31], 0x141: <int>[0x4C, 30],
    0x142: <int>[0x6C, 30], 0x17F: <int>[0x73, 30],
  };

  static const Map<int, int> _markWeights = <int, int>{
    0x300: 4, 0x301: 2, 0x302: 8, 0x303: 18, 0x304: 26, 0x306: 6, 0x307: 20, 0x308: 14, 0x30A: 12, 0x30B: 16, 0x30C: 10, 0x327: 22, 0x328: 24,
  };

}

class _CollationElement {
  const _CollationElement(this.primary, this.secondary, this.tertiary);

  final int primary;
  final int secondary;
  final int tertiary;
}

class _CollationKeys {
  const _CollationKeys(this.primary, this.secondary, this.tertiary);

  final List<int> primary;
  final List<int> secondary;
  final List<int> tertiary;
}
