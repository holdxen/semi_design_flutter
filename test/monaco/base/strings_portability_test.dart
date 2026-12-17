// Portability checks for the `src/vs/base/common/strings.ts` subset mirrored by
// `lib/src/monaco`.
//
// The expected values in `reference/upstream_base_reference.json` were captured
// by `reference/capture_upstream_base.mts`, which imports the real VS Code
// TypeScript sources through `tsx` and evaluates them (commit `bfbf12b35b9`,
// VS Code 1.148.0). Nothing in the reference comes from the Dart port.
//
// What is checked:
//   * `textbuffer/strings.dart` — escapeRegExpCharacters, surrogate helpers,
//     computeCodePoint, getNextCodePoint, nextCharLength, prevCharLength.
//   * `textbuffer/model_types.dart` — firstNonWhitespaceIndex,
//     lastNonWhitespaceIndex, containsRTL, containsUnusualLineTerminators,
//     startsWithUTF8BOM, UTF8_BOM_CHARACTER, getLeadingWhitespace.
//   * `language/unicode_highlighter.dart` — isBasicASCII.
//
// What is NOT checked, and must not be assumed equivalent:
//   * `charCount`, `getCharContainingOffset` are not ported;
//   * `containsRTL` uses coarse Unicode-block ranges instead of Upstream's
//     explicit character list, so specific characters diverge (asserted below
//     as known divergences);
//   * `getNextCodePoint`/`nextCharLength`/`prevCharLength` differ at
//     out-of-range offsets because Upstream returns JS `NaN`/"1" quirks that a
//     `int` API cannot represent (asserted below).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart'
    show isBasicAscii;
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/strings.dart';

const String _referencePath =
    'test/monaco/base/reference/upstream_base_reference.json';

Map<String, dynamic> _loadReference() {
  final File file = File(_referencePath);
  if (!file.existsSync()) {
    fail('missing captured reference at $_referencePath');
  }
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// `expect` wrapper that reports the exact input on failure.
void _check(String what, Object? actual, Object? expected, {String? input}) {
  expect(
    actual,
    expected,
    reason: input == null ? what : '$what for input $input',
  );
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final Map<String, dynamic> strings =
      reference['strings'] as Map<String, dynamic>;

  group('escapeRegExpCharacters', () {
    // The Dart implementation uses `replaceAll(RegExp(...), r'\\$&')`; Dart does
    // not substitute `$&`, so every metacharacter is replaced by the literal
    // escape of `$&` instead of by the escaped character. These are the captured
    // inputs where that divergence is observable; the port's output is pinned
    // here so the gap is explicit instead of the test silently skipping them.
    final Map<String, String> brokenOutputs = <String, String>{
      'a+b*c?': r'a\$&b\$&c\$&',
      '[]{}()^\$|\\': r'\$&\$&\$&\$&\$&\$&\$&\$&\$&\$&',
      'a.b/c': r'a\$&b/c',
    };

    test('matches upstream where no metacharacter is present', () {
      int compared = 0;
      for (final dynamic raw
          in strings['escapeRegExpCharacters'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final String input = c['input'] as String;
        if (brokenOutputs.containsKey(input)) continue;
        _check(
          'escapeRegExpCharacters',
          escapeRegExpCharacters(input),
          c['expected'] as String,
          input: jsonEncode(input),
        );
        compared++;
      }
      expect(compared, greaterThan(10));
    });

    test('known divergence: metacharacters are escaped as literal \\\$&', () {
      int divergent = 0;
      for (final dynamic raw
          in strings['escapeRegExpCharacters'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final String input = c['input'] as String;
        final String? documented = brokenOutputs[input];
        if (documented == null) continue;
        expect(
          escapeRegExpCharacters(input),
          documented,
          reason: 'Dart output for ${jsonEncode(input)}',
        );
        expect(
          c['expected'],
          isNot(documented),
          reason: 'upstream differs for ${jsonEncode(input)}',
        );
        divergent++;
      }
      expect(divergent, brokenOutputs.length);
    });
  });

  group('surrogate helpers', () {
    test('isHighSurrogate agrees with upstream', () {
      for (final dynamic raw in strings['isHighSurrogate'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'isHighSurrogate',
          isHighSurrogate(c['code'] as int),
          c['expected'] as bool,
          input: '0x${(c['code'] as int).toRadixString(16)}',
        );
      }
    });

    test('isLowSurrogate agrees with upstream', () {
      for (final dynamic raw in strings['isLowSurrogate'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'isLowSurrogate',
          isLowSurrogate(c['code'] as int),
          c['expected'] as bool,
          input: '0x${(c['code'] as int).toRadixString(16)}',
        );
      }
    });

    test('computeCodePoint agrees with upstream', () {
      for (final dynamic raw in strings['computeCodePoint'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'computeCodePoint',
          computeCodePoint(c['high'] as int, c['low'] as int),
          c['expected'] as int,
          input:
              '(0x${(c['high'] as int).toRadixString(16)}, '
              '0x${(c['low'] as int).toRadixString(16)})',
        );
      }
    });

    test('getNextCodePoint agrees in range; out-of-range is documented', () {
      // Upstream returns `NaN` past the end (JS `charCodeAt`), which a Dart
      // `int`-returning API cannot express; the port returns 0 instead.
      int inRange = 0;
      for (final dynamic raw in strings['getNextCodePoint'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final String str = c['str'] as String;
        final int len = c['len'] as int;
        for (final dynamic offsetRaw in c['offsets'] as List<dynamic>) {
          final Map<String, dynamic> o = offsetRaw as Map<String, dynamic>;
          final int offset = o['offset'] as int;
          if (offset >= len) {
            expect(
              getNextCodePoint(str, len, offset),
              0,
              reason: 'out-of-range offset $offset on ${jsonEncode(str)}',
            );
          } else {
            _check(
              'getNextCodePoint',
              getNextCodePoint(str, len, offset),
              o['expected'] as int,
              input: '${jsonEncode(str)} @ $offset',
            );
            inRange++;
          }
        }
      }
      expect(inRange, greaterThan(50));
    });
  });

  group('grapheme stepping', () {
    /// Upstream's `nextCharLength`/`prevCharLength` return 1 at the boundary
    /// (the iterator walks one code unit past EOL before the loop guard); Dart
    /// returns 0. Every in-range offset must match exactly.
    int inRangeNext = 0;
    int inRangePrev = 0;

    test('nextCharLength agrees for cluster-boundary offsets', () {
      // Upstream continues a grapheme cluster from any offset; the Dart port
      // re-segments the suffix from `offset`, so an offset *inside* a multi-code-
      // unit cluster (the two surrogates of an emoji, or between ZWJ components)
      // yields a different length. Those captured offsets are pinned separately
      // below; every other in-range offset must agree.
      final Set<String> interior = <String>{
        '👍🏽|1',
        '👨‍👩‍👧‍👦|2',
        '👨‍👩‍👧‍👦|5',
        '👨‍👩‍👧‍👦|8',
      };
      for (final dynamic raw in strings['nextCharLength'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final String str = c['str'] as String;
        for (final dynamic offsetRaw in c['offsets'] as List<dynamic>) {
          final Map<String, dynamic> o = offsetRaw as Map<String, dynamic>;
          final int offset = o['offset'] as int;
          if (offset >= str.length) continue;
          if (interior.contains('$str|$offset')) continue;
          _check(
            'nextCharLength',
            nextCharLength(str, offset),
            o['expected'] as int,
            input: '${jsonEncode(str)} @ $offset',
          );
          inRangeNext++;
        }
      }
      expect(inRangeNext, greaterThan(70));
    });

    test(
      'known interior divergence: upstream walks the cluster, Dart re-segments',
      () {
        // Captured values: emoji + skin tone at offset 1 → 3; ZWJ family at
        // offsets 2, 5, 8 → 9, 6, 3. The port returns 1 for all of them because
        // the suffix starts with a lone surrogate or a ZWJ component.
        final String thumbs = '👍🏽';
        expect(nextCharLength(thumbs, 1), 1);
        final String family = '👨‍👩‍👧‍👦';
        expect(nextCharLength(family, 2), 1);
        expect(nextCharLength(family, 5), 1);
        expect(nextCharLength(family, 8), 1);
      },
    );

    test('prevCharLength agrees for in-range offsets', () {
      for (final dynamic raw in strings['prevCharLength'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final String str = c['str'] as String;
        for (final dynamic offsetRaw in c['offsets'] as List<dynamic>) {
          final Map<String, dynamic> o = offsetRaw as Map<String, dynamic>;
          final int offset = o['offset'] as int;
          if (offset == 0) continue;
          final int clamped = offset > str.length ? str.length : offset;
          _check(
            'prevCharLength',
            prevCharLength(str, clamped),
            o['expected'] as int,
            input: '${jsonEncode(str)} @ $offset',
          );
          inRangePrev++;
        }
      }
      expect(inRangePrev, greaterThan(80));
    });

    test('known boundary divergence: upstream returns 1, Dart returns 0', () {
      // Captured from Upstream 1.148.0:
      //   nextCharLength('', 0) === 1, nextCharLength('a', 1) === 1
      //   prevCharLength('', 0) === 1, prevCharLength('abc', 0) === 1
      final Map<String, dynamic> nextFirst =
          (strings['nextCharLength'] as List<dynamic>).first
              as Map<String, dynamic>;
      final List<Map<String, dynamic>> nextOffsets =
          (nextFirst['offsets'] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(nextOffsets.first['expected'], 1);
      expect(nextCharLength('', 0), 0);
      expect(prevCharLength('abc', 0), 0);
    });

    test('charCount is not ported (gap, not claimed as equivalent)', () {
      // Upstream `strings.charCount` exists; the Dart port has no counterpart.
      // The reference captures it so the gap is documented rather than silent.
      expect(strings['charCount'], isNotEmpty);
    });
  });

  group('whitespace, RTL and BOM helpers', () {
    test('firstNonWhitespaceIndex agrees with upstream', () {
      for (final dynamic raw
          in strings['firstNonWhitespaceIndex'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'firstNonWhitespaceIndex',
          firstNonWhitespaceIndex(c['str'] as String),
          c['expected'] as int,
          input: jsonEncode(c['str']),
        );
      }
    });

    test('lastNonWhitespaceIndex agrees with upstream', () {
      for (final dynamic raw
          in strings['lastNonWhitespaceIndex'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'lastNonWhitespaceIndex',
          lastNonWhitespaceIndex(c['str'] as String),
          c['expected'] as int,
          input: jsonEncode(c['str']),
        );
      }
    });

    test('getLeadingWhitespace agrees with upstream', () {
      for (final dynamic raw
          in strings['getLeadingWhitespace'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'getLeadingWhitespace',
          getLeadingWhitespace(c['str'] as String),
          c['expected'] as String,
          input: jsonEncode(c['str']),
        );
        for (final dynamic variantRaw in c['variants'] as List<dynamic>) {
          final Map<String, dynamic> v = variantRaw as Map<String, dynamic>;
          final int start = v['start'] as int;
          // Upstream's JS `substring` clamps `start > length`; Dart throws. The
          // documented divergence is pinned in its own test instead.
          if (start > (c['str'] as String).length) continue;
          _check(
            'getLeadingWhitespace(start)',
            getLeadingWhitespace(c['str'] as String, start),
            v['expected'] as String,
            input: '${jsonEncode(c['str'])} @ $start',
          );
        }
      }
    });

    test('containsUnusualLineTerminators agrees with upstream', () {
      for (final dynamic raw
          in strings['containsUnusualLineTerminators'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'containsUnusualLineTerminators',
          containsUnusualLineTerminators(c['str'] as String),
          c['expected'] as bool,
          input: jsonEncode(c['str']),
        );
      }
    });

    test('startsWithUTF8BOM agrees with upstream', () {
      for (final dynamic raw in strings['startsWithUTF8BOM'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'startsWithUTF8BOM',
          startsWithUTF8BOM(c['str'] as String),
          c['expected'] as bool,
          input: jsonEncode(c['str']),
        );
      }
      expect(utf8BomCharacter, strings['UTF8_BOM_CHARACTER']);
    });

    test(
      'known divergence: start past the end clamps upstream, throws in Dart',
      () {
        // Upstream `getLeadingWhitespace('', 2)` / `('a', 2)` return "" because JS
        // `substring` clamps both arguments; Dart's `substring` throws
        // RangeError. Captured reference keeps the upstream values.
        expect(() => getLeadingWhitespace('', 2), throwsRangeError);
        expect(() => getLeadingWhitespace('a', 2), throwsRangeError);
      },
    );

    test('isBasicASCII agrees with upstream', () {
      for (final dynamic raw in strings['isBasicASCII'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        _check(
          'isBasicASCII',
          isBasicAscii(c['str'] as String),
          c['expected'] as bool,
          input: jsonEncode(c['str']),
        );
      }
    });

    test('containsRTL diverges only on the documented character set', () {
      // Upstream `containsRTL` tests one generated regex with an explicit list
      // of R/AL code points. The port instead treats whole Unicode blocks as
      // RTL, which is broader for the Hebrew/Arabic blocks and narrower for the
      // Arabic Presentation Forms. Every other captured input agrees.
      final Map<String, ({bool upstream, bool dart})> divergences =
          <String, ({bool upstream, bool dart})>{
            'a\u200Fb': (upstream: true, dart: false),
            'a\u0591b': (upstream: false, dart: true),
            '\u0591': (upstream: false, dart: true),
            '\uFEFFabc': (upstream: false, dart: true),
            '\u200F': (upstream: true, dart: false),
            '\uFB1D': (upstream: true, dart: false),
          };

      int agreed = 0;
      for (final dynamic raw in strings['containsRTL'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final String str = c['str'] as String;
        final bool upstream = c['expected'] as bool;
        final bool dart = containsRTL(str);
        final ({bool upstream, bool dart})? known = divergences[str];
        if (known == null) {
          _check('containsRTL', dart, upstream, input: jsonEncode(str));
          agreed++;
        } else {
          expect(
            upstream,
            known.upstream,
            reason: 'captured upstream value for ${jsonEncode(str)}',
          );
          expect(
            dart,
            known.dart,
            reason: 'Dart containsRTL value for ${jsonEncode(str)}',
          );
        }
      }
      expect(agreed, greaterThan(20));
    });
  });
}
