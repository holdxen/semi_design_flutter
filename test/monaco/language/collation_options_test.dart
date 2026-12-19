// `SortLinesCommand._COLLATOR = safeIntl.Collator()` (`sortLinesCommand.ts:16`)
// resolves to `new Intl.Collator(undefined, undefined)`: the **host locale**
// with `sensitivity: 'variant'`, `caseFirst: 'false'`, `numeric: false`,
// `ignorePunctuation: false` (`base/common/date.ts:306-314`). The port models
// those options explicitly so the behaviour is inspectable and testable
// beyond the captured `en-US` tables.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/collation.dart';

int _compare(
  String a,
  String b, {
  bool numeric = false,
  bool ignorePunctuation = false,
  MonacoCollationLocale locale = MonacoCollationLocale.enUs,
}) => MonacoCollator(
  numeric: numeric,
  ignorePunctuation: ignorePunctuation,
  locale: locale,
).compare(a, b);

void main() {
  group('numeric', () {
    test('default is lexicographic (a10 < a2)', () {
      expect(_compare('a10', 'a2'), lessThan(0));
    });

    test('numeric compares digit runs by value', () {
      expect(_compare('a10', 'a2', numeric: true), greaterThan(0));
      expect(_compare('a2', 'a10', numeric: true), lessThan(0));
      expect(_compare('a2b', 'a10b', numeric: true), lessThan(0));
      // Leading zeros are insignificant, and a shorter run sorts first.
      expect(_compare('a007', 'a7', numeric: true), 0);
      expect(_compare('a7', 'a10', numeric: true), lessThan(0));
    });

    test('numeric keeps non-digit segments lexicographic', () {
      expect(_compare('item1', 'item-1', numeric: true), isNot(0));
      expect(_compare('a', 'a1', numeric: true), lessThan(0));
    });
  });

  group('ignorePunctuation', () {
    test('default keeps punctuation significant', () {
      expect(_compare('co-op', 'coop'), isNot(0));
    });

    test('ignorePunctuation drops punctuation-only differences', () {
      expect(_compare('co-op', 'coop', ignorePunctuation: true), 0);
      expect(_compare('a.b', 'ab', ignorePunctuation: true), 0);
      // Digits and letters still compare: punctuation is only "ignorable".
      expect(_compare('a.b', 'a.c', ignorePunctuation: true), lessThan(0));
    });

    test('ignorePunctuation keeps distinct words distinct', () {
      expect(_compare('a-b', 'a_b', ignorePunctuation: true), 0);
      expect(_compare('ab', 'ba', ignorePunctuation: true), lessThan(0));
    });
  });

  group('locale repertoire', () {
    test('en-US sorts ä next to a', () {
      expect(_compare('ä', 'b'), lessThan(0));
      expect(_compare('ä', 'a'), greaterThan(0));
    });

    test('Swedish sorts å/ä/ö after z', () {
      expect(_compare('ä', 'z', locale: MonacoCollationLocale.swedish),
          greaterThan(0));
      expect(_compare('ö', 'ä', locale: MonacoCollationLocale.swedish),
          greaterThan(0));
      expect(_compare('å', 'ä', locale: MonacoCollationLocale.swedish),
          lessThan(0));
      expect(_compare('z', 'ä', locale: MonacoCollationLocale.swedish),
          lessThan(0));
      // Uppercase still sorts after lowercase in the `sv` repertoire.
      expect(_compare('Ä', 'ä', locale: MonacoCollationLocale.swedish),
          greaterThan(0));
    });

    test('German phonebook expands umlauts', () {
      expect(
        _compare('ä', 'ae', locale: MonacoCollationLocale.germanPhonebook),
        0,
      );
      expect(
        _compare('ß', 'ss', locale: MonacoCollationLocale.germanPhonebook),
        0,
      );
      expect(
        _compare('müller', 'mueller',
            locale: MonacoCollationLocale.germanPhonebook),
        0,
      );
      // Plain `de` uses the standard ordering, where `ü` is `u` + accent.
      expect(
        _compare('müller', 'mueller', locale: MonacoCollationLocale.enUs),
        isNot(0),
      );
    });
  });

  group('localeFromTag', () {
    test('maps BCP 47 tags to the supported repertoires', () {
      expect(
        MonacoCollationOptions.localeFromTag('sv-SE'),
        MonacoCollationLocale.swedish,
      );
      expect(
        MonacoCollationOptions.localeFromTag('fi'),
        MonacoCollationLocale.swedish,
      );
      expect(
        MonacoCollationOptions.localeFromTag('de-u-co-phonebk'),
        MonacoCollationLocale.germanPhonebook,
      );
      expect(
        MonacoCollationOptions.localeFromTag('en-US'),
        MonacoCollationLocale.enUs,
      );
      expect(MonacoCollationOptions.localeFromTag(null),
          MonacoCollationLocale.enUs);
      // Unknown locales keep the captured en-US tables (documented deviation).
      expect(
        MonacoCollationOptions.localeFromTag('zh-CN'),
        MonacoCollationLocale.enUs,
      );
    });

    test('forOptions carries every Intl.CollatorOptions field', () {
      const MonacoCollationOptions options = MonacoCollationOptions(
        sensitivity: MonacoCollationSensitivity.accent,
        caseFirst: MonacoCaseFirst.upper,
        numeric: true,
        ignorePunctuation: true,
        locale: MonacoCollationLocale.swedish,
      );
      final MonacoCollator collator = MonacoCollator.forOptions(options);
      expect(collator.sensitivity, MonacoCollationSensitivity.accent);
      expect(collator.caseFirst, MonacoCaseFirst.upper);
      expect(collator.numeric, isTrue);
      expect(collator.ignorePunctuation, isTrue);
      expect(collator.locale, MonacoCollationLocale.swedish);
    });
  });
}
