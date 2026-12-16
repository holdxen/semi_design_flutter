import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'semi_locale_data.dart';

/// Built-in text and accessibility labels for Semi Design components.
///
/// Use [of] from a widget's build context. Widgets outside [SemiApp] fall back
/// to Simplified Chinese; [SemiApp] installs [delegate] automatically.
///
/// The built-in data ships the same 57 locale packs as upstream Semi Design
/// (`@douyinfe/semi-ui` `packages/semi-ui/locale/source`), so `zh_CN` and the
/// 56 other locales resolve from [supportedLocales]. Packs only carry values
/// that have an upstream translation (plus the Flutter-port-only strings);
/// missing keys fall back to `en_US`, then `zh_CN` (see
/// `semi_locale_data.dart` and `docs/semi_app.md`).
abstract class SemiLocalizations {
  const SemiLocalizations();

  static const Locale zhCNLocale = Locale('zh', 'CN');
  static const Locale enUSLocale = Locale('en', 'US');

  /// All built-in locales, in resolution order (Simplified Chinese first).
  static const List<Locale> supportedLocales = semiSupportedLocales;

  static const LocalizationsDelegate<SemiLocalizations> delegate =
      _SemiLocalizationsDelegate();
  static const SemiLocalizations zhCN = _SemiLocalePack('zh_CN');
  static const SemiLocalizations enUS = _SemiLocalePack('en_US');

  static SemiLocalizations of(BuildContext context) =>
      Localizations.of<SemiLocalizations>(context, SemiLocalizations) ?? zhCN;

  /// Whether a built-in pack exists for [locale]'s language.
  static bool supportsLocale(Locale locale) =>
      semiDefaultLocaleByLanguage.containsKey(
        locale.languageCode.toLowerCase(),
      );

  /// Resolves [locale] to the closest built-in pack.
  ///
  /// Exact language+region matches win; a region-less pack of the same
  /// language comes next (e.g. `de_AT` → `de`); otherwise the language default
  /// applies (`en_AU` → `en_US`, `zh_HK` → `zh_TW`, `fr_FR` → `fr`). Unknown
  /// languages fall back to Simplified Chinese.
  static SemiLocalizations forLocale(Locale locale) {
    final code = _resolveCode(locale);
    return _packs.putIfAbsent(code, () => _SemiLocalePack(code));
  }

  static final Map<String, SemiLocalizations> _packs =
      <String, SemiLocalizations>{};

  static String _resolveCode(Locale locale) {
    final language = locale.languageCode.toLowerCase();
    final country = locale.countryCode?.toUpperCase();

    // 1. Exact language + region.
    if (country != null) {
      for (final entry in semiLocaleTags.entries) {
        final parts = entry.value.split('-');
        if (parts.length > 1 &&
            parts[0].toLowerCase() == language &&
            parts[1].toUpperCase() == country) {
          return entry.key;
        }
      }
    }

    // 2. Region-less pack of the same language.
    for (final entry in semiLocaleTags.entries) {
      final parts = entry.value.split('-');
      if (parts.length == 1 && parts[0].toLowerCase() == language) {
        return entry.key;
      }
    }

    // 3. Traditional Chinese regions without an exact pack.
    if (language == 'zh' && const {'TW', 'HK', 'MO'}.contains(country)) {
      return 'zh_TW';
    }

    // 4. Curated / first pack of that language.
    return semiDefaultLocaleByLanguage[language] ?? 'zh_CN';
  }

  String get localeName;

  // Shared component text.
  String get close;
  String get cancel;
  String get noData;
  String get search;
  String get clear;
  String get confirm;
  String get ok;
  String get create;
  String get optional;
  String get imageCrop;

  // Date picker.
  List<String> get weekdays;
  List<String> get months;
  String get datePresets;
  String get dateBackToSelect;
  String get selectTime;
  String monthTitle(int year, int month);
  String monthLabel(int month);
  String get previousYear;
  String get previousMonth;
  String get nextMonth;
  String get nextYear;
  String get chooseDate;
  String get changeDate;
  String get clearRangeDate;

  // Time picker.
  String get chooseTime;
  String get chooseTimeRange;
  String get beginTime;
  String get endTime;
  String get hour;
  String get minute;
  String get second;
  String get am;
  String get pm;
  String get defaultTimeFormat;
  String get defaultTimeFormat12Hours;
  String get timeRangeSeparator;

  // Pagination.
  String totalPages(int total);
  String pageSize(int size);
  String get jumpTo;
  String get page;
  String paginationPage(int current, int total);
  String get previousPage;
  String get nextPage;
  String get morePages;

  // Tree and selection components.
  String get filterTree;
  String get filterTreeSelect;
  String get clearTreeSelectValue;
  String get treeSelectLabel;
  String get cascaderLabel;
  String get clearCascaderValue;

  // Transfer.
  String get transferNoSearchResult;
  String get transferEmptyRight;
  String get transferSelectAll;
  String get transferClearSelectAll;
  String transferTotal(int total);
  String transferSelected(int total);

  // Upload.
  String get uploadMainText;
  String get uploadIllegalTips;
  String get uploadLegalTips;
  String get uploadRetry;
  String get uploadReplace;
  String get uploadSelectedFiles;
  String get uploadIllegalSize;
  String get uploadFailure;
  String get uploadProgress;
  String get uploadFileUnitKb;
  String get uploadFileUnitMb;

  // Feedback and image preview.
  String get feedbackPlaceholder;
  String get feedbackOptionalPlaceholder;
  String get feedbackSubmit;
  String get imagePrevious;
  String get imageNext;
  String get imageZoomOut;
  String get imageZoomIn;
  String get imageOriginalSize;
  String get imageFit;
  String get imageRotate;
  String get imageDownload;
  String imagePageOf(int current, int total);

  // Navigation, tabs and user guide.
  String get expandSidebar;
  String get collapseSidebar;
  String get tabsMore;
  String get guideSkip;
  String get guideNext;
  String get guidePrevious;
  String get guideFinish;

  // Modal and popconfirm.
  String get modalOk;
  String get popconfirmConfirm;

  // Typography selection menu.
  String get typographyCopy;
  String get typographyCopied;
  String get typographySelectAll;

  // Form validation messages.
  String formRequired(String label);
  String formWhitespace(String label);
  String formType(String label, String type);
  String formLength(String label, int length);
  String formMinLength(String label, double min);
  String formMaxLength(String label, double max);
  String formNumberLength(String label, int length);
  String formNumberMin(String label, double min);
  String formNumberMax(String label, double max);
  String formEnum(String label, String values);
  String formPattern(String label);

  // Additional component accessibility text.
  String colorRange(String saturation, String brightness);
  String avatarRemaining(int count, String altList);
  String get uploadProgressSemantics;
  String get sideNavigation;
  String get chromeTabs;
  String get breadcrumb;
  String get expandBreadcrumb;
  String previousCarouselItem(int index);
  String nextCarouselItem(int index);
  String get colorLabel;
  String get alphaLabel;
  String closeTag(String text);
  String get reorder;
  String get clearTagInput;
  String get avatarMore;

  // Chrome tabs (qn-chrome-tabs dictionary; no upstream Semi locale keys).
  String get chromeTabClose;
  String get chromeTabAddTab;
  String get chromeTabAddTabTitle;
  String get chromeTabSelectGroup;
  String get chromeTabRename;
  String get chromeTabDelete;
  String get chromeTabAddGroup;
  String get chromeTabCloseLeft;
  String get chromeTabCloseRight;
  String get chromeTabCloseOthers;
  String get chromeTabScrollLeft;
  String get chromeTabScrollRight;
}

/// A single built-in pack. Missing keys fall back to `en_US`, then `zh_CN`.
class _SemiLocalePack extends SemiLocalizations {
  const _SemiLocalePack(this.code);

  final String code;

  static Object? _lookup(String code, String key) =>
      semiLocaleData[code]![key] ??
      semiLocaleData['en_US']![key] ??
      semiLocaleData['zh_CN']![key];

  Object? _raw(String key) => _lookup(code, key);

  String _s(String key) => _raw(key)! as String;

  List<String> _l(String key) => (_raw(key)! as List).cast<String>();

  /// Replaces `{0}`, `{1}`, … placeholders with the method arguments.
  String _f(String key, List<Object?> args) {
    var template = _s(key);
    for (var i = 0; i < args.length; i++) {
      template = template.replaceAll('{$i}', '${args[i]}');
    }
    return template;
  }

  String _monthName(int month) =>
      month >= 1 && month <= months.length ? months[month - 1] : '$month';

  String _month(String key, int month) {
    return _s(key)
        .replaceAll('{monthNumber}', '$month')
        .replaceAll('{monthName}', _monthName(month));
  }

  @override
  String get localeName => _s('localeName');

  @override
  String get close => _s('close');
  @override
  String get cancel => _s('cancel');
  @override
  String get noData => _s('noData');
  @override
  String get search => _s('search');
  @override
  String get clear => _s('clear');
  @override
  String get confirm => _s('confirm');
  @override
  String get ok => _s('ok');
  @override
  String get create => _s('create');
  @override
  String get optional => _s('optional');
  @override
  String get imageCrop => _s('imageCrop');

  @override
  List<String> get weekdays => _l('weekdays');
  @override
  List<String> get months => _l('months');
  @override
  String get datePresets => _s('datePresets');
  @override
  String get dateBackToSelect => _s('dateBackToSelect');
  String get selectTime => _s('selectTime');
  @override
  String monthTitle(int year, int month) =>
      _s('monthTitle')
          .replaceAll('{year}', '$year')
          .replaceAll('{monthNumber}', '$month')
          .replaceAll('{monthName}', _monthName(month));
  @override
  String monthLabel(int month) => _month('monthLabel', month);
  @override
  String get previousYear => _s('previousYear');
  @override
  String get previousMonth => _s('previousMonth');
  @override
  String get nextMonth => _s('nextMonth');
  @override
  String get nextYear => _s('nextYear');
  @override
  String get chooseDate => _s('chooseDate');
  @override
  String get changeDate => _s('changeDate');
  @override
  String get clearRangeDate => _s('clearRangeDate');

  @override
  String get chooseTime => _s('chooseTime');
  @override
  String get chooseTimeRange => _s('chooseTimeRange');
  @override
  String get beginTime => _s('beginTime');
  @override
  String get endTime => _s('endTime');
  @override
  String get hour => _s('hour');
  @override
  String get minute => _s('minute');
  @override
  String get second => _s('second');
  @override
  String get am => _s('am');
  @override
  String get pm => _s('pm');
  @override
  String get defaultTimeFormat => _s('defaultTimeFormat');
  @override
  String get defaultTimeFormat12Hours => _s('defaultTimeFormat12Hours');
  @override
  String get timeRangeSeparator => _s('timeRangeSeparator');

  @override
  String totalPages(int total) => _f('totalPages', [total]);
  @override
  String pageSize(int size) => _f('pageSize', [size]);
  @override
  String get jumpTo => _s('jumpTo');
  @override
  String get page => _s('page');
  @override
  String paginationPage(int current, int total) =>
      _f('paginationPage', [current, total]);
  @override
  String get previousPage => _s('previousPage');
  @override
  String get nextPage => _s('nextPage');
  @override
  String get morePages => _s('morePages');

  @override
  String get filterTree => _s('filterTree');
  @override
  String get filterTreeSelect => _s('filterTreeSelect');
  @override
  String get clearTreeSelectValue => _s('clearTreeSelectValue');
  @override
  String get treeSelectLabel => _s('treeSelectLabel');
  @override
  String get cascaderLabel => _s('cascaderLabel');
  @override
  String get clearCascaderValue => _s('clearCascaderValue');

  @override
  String get transferNoSearchResult => _s('transferNoSearchResult');
  @override
  String get transferEmptyRight => _s('transferEmptyRight');
  @override
  String get transferSelectAll => _s('transferSelectAll');
  @override
  String get transferClearSelectAll => _s('transferClearSelectAll');
  @override
  String transferTotal(int total) => _f('transferTotal', [total]);
  @override
  String transferSelected(int total) => _f('transferSelected', [total]);

  @override
  String get uploadMainText => _s('uploadMainText');
  @override
  String get uploadIllegalTips => _s('uploadIllegalTips');
  @override
  String get uploadLegalTips => _s('uploadLegalTips');
  @override
  String get uploadRetry => _s('uploadRetry');
  @override
  String get uploadReplace => _s('uploadReplace');
  @override
  String get uploadSelectedFiles => _s('uploadSelectedFiles');
  @override
  String get uploadIllegalSize => _s('uploadIllegalSize');
  @override
  String get uploadFailure => _s('uploadFailure');
  @override
  String get uploadProgress => _s('uploadProgress');
  @override
  String get uploadFileUnitKb => _s('uploadFileUnitKb');
  @override
  String get uploadFileUnitMb => _s('uploadFileUnitMb');

  @override
  String get feedbackPlaceholder => _s('feedbackPlaceholder');
  @override
  String get feedbackOptionalPlaceholder => _s('feedbackOptionalPlaceholder');
  @override
  String get feedbackSubmit => _s('feedbackSubmit');
  @override
  String get imagePrevious => _s('imagePrevious');
  @override
  String get imageNext => _s('imageNext');
  @override
  String get imageZoomOut => _s('imageZoomOut');
  @override
  String get imageZoomIn => _s('imageZoomIn');
  @override
  String get imageOriginalSize => _s('imageOriginalSize');
  @override
  String get imageFit => _s('imageFit');
  @override
  String get imageRotate => _s('imageRotate');
  @override
  String get imageDownload => _s('imageDownload');
  @override
  String imagePageOf(int current, int total) =>
      _f('imagePageOf', [current, total]);

  @override
  String get expandSidebar => _s('expandSidebar');
  @override
  String get collapseSidebar => _s('collapseSidebar');
  @override
  String get tabsMore => _s('tabsMore');
  @override
  String get guideSkip => _s('guideSkip');
  @override
  String get guideNext => _s('guideNext');
  @override
  String get guidePrevious => _s('guidePrevious');
  @override
  String get guideFinish => _s('guideFinish');

  @override
  String get modalOk => _s('modalOk');
  @override
  String get popconfirmConfirm => _s('popconfirmConfirm');

  @override
  String get typographyCopy => _s('typographyCopy');
  @override
  String get typographyCopied => _s('typographyCopied');
  @override
  String get typographySelectAll => _s('typographySelectAll');

  @override
  String formRequired(String label) => _f('formRequired', [label]);
  @override
  String formWhitespace(String label) => _f('formWhitespace', [label]);
  @override
  String formType(String label, String type) => _f('formType', [label, type]);
  @override
  String formLength(String label, int length) =>
      _f('formLength', [label, length]);
  @override
  String formMinLength(String label, double min) =>
      _f('formMinLength', [label, min]);
  @override
  String formMaxLength(String label, double max) =>
      _f('formMaxLength', [label, max]);
  @override
  String formNumberLength(String label, int length) =>
      _f('formNumberLength', [label, length]);
  @override
  String formNumberMin(String label, double min) =>
      _f('formNumberMin', [label, min]);
  @override
  String formNumberMax(String label, double max) =>
      _f('formNumberMax', [label, max]);
  @override
  String formEnum(String label, String values) =>
      _f('formEnum', [label, values]);
  @override
  String formPattern(String label) => _f('formPattern', [label]);

  @override
  String colorRange(String saturation, String brightness) =>
      _f('colorRange', [saturation, brightness]);
  @override
  String avatarRemaining(int count, String altList) =>
      _f('avatarRemaining', [count, altList]);
  @override
  String get uploadProgressSemantics => _s('uploadProgressSemantics');
  @override
  String get sideNavigation => _s('sideNavigation');
  @override
  String get chromeTabs => _s('chromeTabs');
  @override
  String get breadcrumb => _s('breadcrumb');
  @override
  String get expandBreadcrumb => _s('expandBreadcrumb');
  @override
  String previousCarouselItem(int index) =>
      _f('previousCarouselItem', [index]);
  @override
  String nextCarouselItem(int index) => _f('nextCarouselItem', [index]);
  @override
  String get colorLabel => _s('colorLabel');
  @override
  String get alphaLabel => _s('alphaLabel');
  @override
  String closeTag(String text) => _f('closeTag', [text]);
  @override
  String get reorder => _s('reorder');
  @override
  String get clearTagInput => _s('clearTagInput');
  @override
  String get avatarMore => _s('avatarMore');

  @override
  String get chromeTabClose => _s('chromeTabClose');
  @override
  String get chromeTabAddTab => _s('chromeTabAddTab');
  @override
  String get chromeTabAddTabTitle => _s('chromeTabAddTabTitle');
  @override
  String get chromeTabSelectGroup => _s('chromeTabSelectGroup');
  @override
  String get chromeTabRename => _s('chromeTabRename');
  @override
  String get chromeTabDelete => _s('chromeTabDelete');
  @override
  String get chromeTabAddGroup => _s('chromeTabAddGroup');
  @override
  String get chromeTabCloseLeft => _s('chromeTabCloseLeft');
  @override
  String get chromeTabCloseRight => _s('chromeTabCloseRight');
  @override
  String get chromeTabCloseOthers => _s('chromeTabCloseOthers');
  @override
  String get chromeTabScrollLeft => _s('chromeTabScrollLeft');
  @override
  String get chromeTabScrollRight => _s('chromeTabScrollRight');
}

class _SemiLocalizationsDelegate
    extends LocalizationsDelegate<SemiLocalizations> {
  const _SemiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => SemiLocalizations.supportsLocale(locale);

  @override
  Future<SemiLocalizations> load(Locale locale) =>
      SynchronousFuture<SemiLocalizations>(SemiLocalizations.forLocale(locale));

  @override
  bool shouldReload(_SemiLocalizationsDelegate old) => false;
}
