// Upstream-derived unit tests for the quick-outline display helpers and fuzzy
// scoring (MON-F-47).
//
// Reference:
//  * `src/vs/editor/common/languages.ts` `SymbolKinds.toIcon`, `symbolKindNames`
//    and `getAriaLabelForSymbol`;
//  * `src/vs/editor/contrib/quickAccess/browser/gotoSymbolQuickAccess.ts`
//    `NLS_SYMBOL_KIND_CACHE` group titles and `compareByKindAndScore`
//    (kind labels are compared with `localeCompare`);
//  * `src/vs/base/common/fuzzyScorer.ts` `scoreFuzzy2` / `prepareQuery`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/fuzzy_match.dart';

void main() {
  group('symbol kind display helpers', () {
    test('maps every LSP symbol kind to its upstream codicon name', () {
      const Map<String, String> expected = <String, String>{
        'file': 'symbol-file',
        'module': 'symbol-module',
        'namespace': 'symbol-namespace',
        'package': 'symbol-namespace',
        'class': 'symbol-class',
        'method': 'symbol-method',
        'property': 'symbol-property',
        'field': 'symbol-field',
        'constructor': 'symbol-constructor',
        'enum': 'symbol-enum',
        'enumMember': 'symbol-enum-member',
        'enum-member': 'symbol-enum-member',
        'interface': 'symbol-interface',
        'function': 'symbol-function',
        'variable': 'symbol-variable',
        'constant': 'symbol-constant',
        'string': 'symbol-string',
        'number': 'symbol-number',
        'boolean': 'symbol-boolean',
        'array': 'symbol-array',
        'object': 'symbol-object',
        'key': 'symbol-key',
        'null': 'symbol-null',
        'struct': 'symbol-struct',
        'event': 'symbol-event',
        'operator': 'symbol-operator',
        'typeParameter': 'symbol-type-parameter',
        'type-parameter': 'symbol-type-parameter',
      };
      expected.forEach((String kind, String icon) {
        expect(symbolKindIconName(kind), icon, reason: kind);
      });
      // Unknown kinds fall back to `symbol-property` at the call site.
      expect(symbolKindIconName('doesNotExist'), isNull);
      expect(symbolKindIconName(null), isNull);
    });

    test('group labels and titles match the upstream NLS cache', () {
      expect(symbolKindGroupLabel('class'), 'classes');
      expect(symbolKindGroupLabel('function'), 'functions');
      expect(symbolKindGroupLabel('method'), 'methods');
      expect(symbolKindGroupLabel('property'), 'properties');
      expect(symbolKindGroupLabel('enum'), 'enumerations');
      expect(symbolKindGroupLabel('enumMember'), 'enumeration members');
      expect(symbolKindGroupLabel('typeParameter'), 'type parameters');
      expect(symbolKindGroupLabel('unknown'), 'properties');
      expect(symbolKindGroupTitle('method', 2), 'methods (2)');
      expect(symbolKindGroupTitle('enumMember', 1), 'enumeration members (1)');
      expect(symbolKindGroupTitle(null, 3), 'properties (3)');
    });

    test('display names mirror `symbolKindNames` for accessible labels', () {
      expect(symbolKindDisplayName('function'), 'function');
      expect(symbolKindDisplayName('enum'), 'enumeration');
      expect(symbolKindDisplayName('enumMember'), 'enumeration member');
      expect(symbolKindDisplayName('typeParameter'), 'type parameter');
      expect(symbolKindDisplayName('unknown'), 'property');
    });

    test(
      'kind group label ordering puts "enumeration members" before "enumerations"',
      () {
        // Upstream `compareByKindAndScore` compares the localized group labels,
        // so an enum member sorts before the enum itself (space < 's'), unlike
        // a raw enum-name comparison ("enum" < "enumMember").
        expect(
          symbolKindGroupLabel('enumMember')
              .compareTo(symbolKindGroupLabel('enum')),
          lessThan(0),
        );
        // Other kinds keep the intuitive order either way.
        expect(
          symbolKindGroupLabel('class').compareTo(symbolKindGroupLabel('function')),
          lessThan(0),
        );
        expect(
          symbolKindGroupLabel('method').compareTo(symbolKindGroupLabel('property')),
          lessThan(0),
        );
      },
    );
  });

  group('quickOutlineMatchScore (scoreFuzzy2 port, wave172)', () {
    test('empty pattern matches nothing; non-subsequences do not match', () {
      // Upstream `scoreFuzzy2` -> `fuzzyScore('')` is `undefined` (NO_SCORE2):
      // `filters.ts:703` returns undefined when `patternStart >= patternLen`,
      // so an empty query has no score (the old approximation returned 0).
      expect(quickOutlineMatchScore('', 'anything'), isNull);
      // `prepareQuery('*')` normalizes to '' (wildcards stripped) likewise.
      expect(quickOutlineMatchScore('*', 'anything'), isNull);
      expect(quickOutlineMatchScore('zzz', 'fooBar'), isNull);
      expect(quickOutlineMatchScore('oo', 'fooBar'), isNotNull);
      expect(quickOutlineMatchScore('fb', 'barFoo'), isNull);
    });

    test('a prefix match outranks a middle-of-word match', () {
      // `foo` is a prefix of fooBar and matches at a camel boundary in barFoo.
      expect(
        quickOutlineMatchScore('foo', 'fooBar')!,
        greaterThan(quickOutlineMatchScore('foo', 'barFoo')!),
      );
    });

    test('a contiguous run outranks a scattered subsequence', () {
      expect(
        quickOutlineMatchScore('abc', 'abcd')!,
        greaterThan(quickOutlineMatchScore('abc', 'axbxc')!),
      );
    });

    test('word-start matches are preferred over middle-of-word matches', () {
      // `fb` matches the word starts in `fooBar` and `foo_bar`, but has to
      // cross the middle of the word in `fabric`.
      expect(
        quickOutlineMatchScore('fb', 'fooBar')!,
        greaterThan(quickOutlineMatchScore('fb', 'fabric')!),
      );
    });

    test('an exact full-string match gets the upstream boostFullMatch boost', () {
      // Exact upstream `fuzzyScore` scores (`filters.ts` boostFullMatch adds 2).
      expect(quickOutlineMatchScore('bar', 'bar'), 20);
      expect(quickOutlineMatchScore('bar', 'barFoo'), 18);
      expect(quickOutlineMatchScore('bar', 'bxaXR'), -4);
    });

    test('a shorter candidate wins score ties (length tie-breaker)', () {
      // Same prefix quality; the shorter name should rank at least as high.
      expect(
        quickOutlineMatchScore('foo', 'foo')!,
        greaterThanOrEqualTo(quickOutlineMatchScore('foo', 'foobar')!),
      );
    });
  });
}
