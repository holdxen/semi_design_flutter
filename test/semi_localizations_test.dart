import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  test('built-in locales expose translated dynamic labels', () {
    expect(SemiLocalizations.supportedLocales.length, 57);
    expect(SemiLocalizations.zhCN.totalPages(3), '总页数：3');
    expect(SemiLocalizations.enUS.totalPages(3), 'Total pages: 3');
    expect(SemiLocalizations.zhCN.monthTitle(2026, 11), '2026年 11月');
    expect(SemiLocalizations.enUS.monthTitle(2026, 11), 'November 2026');
  });

  test('v2.106.0 locale refresh updates mapped strings', () {
    final ar = SemiLocalizations.forLocale(const Locale('ar'));
    expect(ar.confirm, 'تأكيد');
    expect(ar.imageCrop, 'قص الصورة');
    expect(ar.selectTime, 'حدد الوقت');

    final tr = SemiLocalizations.forLocale(const Locale('tr', 'TR'));
    expect(tr.page, '');
    expect(tr.imageCrop, 'Resmi kırp');
    expect(tr.monthTitle(2026, 11), 'Kasım 2026');
    expect(tr.selectTime, 'Saat seçin');

    final ko = SemiLocalizations.forLocale(const Locale('ko', 'KR'));
    expect(ko.imageCrop, '이미지 자르기');
    expect(ko.clear, '지우기');
  });

  test('every locale resolves and covers the Chrome-tab strings', () {
    for (final locale in SemiLocalizations.supportedLocales) {
      final strings = SemiLocalizations.forLocale(locale);
      expect(strings.localeName, isNotEmpty);
      expect(strings.chromeTabClose, isNotEmpty);
      expect(strings.chromeTabAddTab, isNotEmpty);
      expect(strings.chromeTabAddTabTitle, isNotEmpty);
      expect(strings.chromeTabSelectGroup, isNotEmpty);
      expect(strings.chromeTabRename, isNotEmpty);
      expect(strings.chromeTabDelete, isNotEmpty);
      expect(strings.chromeTabAddGroup, isNotEmpty);
      expect(strings.chromeTabCloseLeft, isNotEmpty);
      expect(strings.chromeTabCloseRight, isNotEmpty);
      expect(strings.chromeTabCloseOthers, isNotEmpty);
      expect(strings.chromeTabScrollLeft, isNotEmpty);
      expect(strings.chromeTabScrollRight, isNotEmpty);
    }
  });

  test('locale resolution prefers exact tags, then language defaults', () {
    expect(
      SemiLocalizations.forLocale(const Locale('de', 'AT')).localeName,
      'de',
    );
    expect(
      SemiLocalizations.forLocale(const Locale('en', 'GB')).localeName,
      'en_GB',
    );
    expect(
      SemiLocalizations.forLocale(const Locale('en', 'AU')).localeName,
      'en_US',
    );
    expect(
      SemiLocalizations.forLocale(const Locale('zh', 'HK')).localeName,
      'zh_TW',
    );
    expect(
      SemiLocalizations.forLocale(const Locale('fr', 'FR')).localeName,
      'fr',
    );
  });

  test('packs fall back to English for port-only getters', () {
    final fr = SemiLocalizations.forLocale(const Locale('fr', 'FR'));
    expect(fr.previousYear, 'Previous year');
    expect(fr.formRequired('Nom'), 'Nom is required');
    // Upstream-translated keys use the French pack.
    expect(fr.cancel, 'Annuler');
  });

  testWidgets('SemiApp installs and switches Semi localizations', (
    tester,
  ) async {
    await tester.pumpWidget(
      const SemiApp(locale: Locale('en', 'US'), home: _LocalizedProbe()),
    );
    expect(find.text('Total pages: 3'), findsOneWidget);
    expect(find.text('No Result'), findsOneWidget);

    await tester.pumpWidget(
      const SemiApp(locale: Locale('zh', 'CN'), home: _LocalizedProbe()),
    );
    expect(find.text('总页数：3'), findsOneWidget);
    expect(find.text('暂无数据'), findsOneWidget);

    await tester.pumpWidget(
      const SemiApp(locale: Locale('de'), home: _LocalizedProbe()),
    );
    expect(find.text('Seiten gesamt: 3'), findsOneWidget);
    expect(find.text('Kein Ergebnis'), findsOneWidget);
  });

  testWidgets('unsupported locale falls back to Simplified Chinese', (
    tester,
  ) async {
    await tester.pumpWidget(
      const SemiApp(locale: Locale('xx', 'YY'), home: _LocalizedProbe()),
    );
    expect(find.text('总页数：3'), findsOneWidget);
    expect(find.text('暂无数据'), findsOneWidget);
  });
}

class _LocalizedProbe extends StatelessWidget {
  const _LocalizedProbe();

  @override
  Widget build(BuildContext context) {
    final strings = SemiLocalizations.of(context);
    return Column(
      children: [Text(strings.totalPages(3)), Text(strings.noData)],
    );
  }
}
