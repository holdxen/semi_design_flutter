// OS locale detection chain for `contrib/unicodeHighlighter` (wave163).
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/contrib/unicodeHighlighter/browser/unicodeHighlighter.ts:164-173`
//     (`UnicodeHighlighter._updateHighlighter`): `allowedLocales` map keys
//     `'_os'` -> `safeIntl.NumberFormat().value.resolvedOptions().locale`,
//     `'_vscode'` -> `platform.language`, anything else verbatim.
//   * `src/vs/base/common/platform.ts:8,83-111,172`: `LANGUAGE_DEFAULT =
//     'en'`, per-environment `_language`/`_locale` resolution
//     (`:92` desktop, `:110-111` web) and `export const language = _language;`.
//   * `src/vs/base/common/strings.ts:1310-1315` (`AmbiguousCharacters.getInstance`
//     filters `!l.startsWith('_') && Object.hasOwn(data, l)`; no case folding)
//     and `:1329` (`getInstance(locales)`).
//   * `src/vs/editor/common/config/editorOptions.ts:4478` (`allowedLocales`
//     default `{_os: true, _vscode: true}`).
//
// The port replaces `navigator.language` / ICU's `resolvedOptions().locale`
// with Flutter's `PlatformDispatcher.locales` / `.locale`
// (`detectPlatformLocales`), lower-cased for `platform.language`
// (`monacoPlatformLanguage`).  A host-injected `unicodeHighlightLocale`
// (`MonacoUnicodeLocaleDetection`) still wins verbatim.

import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';

/// Minimal target backed by in-memory lines (same shape as `Document`).
class _Lines implements UnicodeCharacterSearcherTarget {
  _Lines(String text) : lines = text.split('\n');

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

const String _cyrillicA = '\u0430'; // AMBIGUOUS with 'a'; native in `ru`

UnicodeHighlightsResult _scan(
  String text, {
  String? osLocale,
  String? vscodeLocale,
  List<String>? allowedLocales,
}) => UnicodeHighlighter(
  options: UnicodeHighlightOptions(
    allowedLocales: allowedLocales == null
        ? const <String>{'_os', '_vscode'}
        : allowedLocales.toSet(),
  ),
  osLocale: osLocale,
  vscodeLocale: vscodeLocale,
).highlightTarget(_Lines(text));

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  MonacoUnicodeLocaleDetection? locale,
  String languageId = 'dart',
  UnicodeHighlighter? unicodeHighlighter,
}) async {
  final MonacoEditorController c = MonacoEditorController(
    text: text,
    languageId: languageId,
  );
  final FocusNode focus = FocusNode();
  addTearDown(() {
    c.dispose();
    focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 300,
          child: SemiCodeEditor(
            controller: c,
            focusNode: focus,
            theme: SemiCodeTheme.vsDark,
            unicodeHighlighter: unicodeHighlighter,
            unicodeHighlightLocale: locale,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  // The view schedules the upstream 250ms document debounce.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return c;
}

List<EditorDecoration> _unicodeDecorations(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return const <EditorDecoration>[];
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  if (layers.isEmpty) return const <EditorDecoration>[];
  return layers.single.decorations
      .where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.unicodeHighlight,
      )
      .toList(growable: false);
}

void main() {
  group('detectPlatformLocales (Platform.locale equivalent chain)', () {
    test('reads the primary locale tag from the injected dispatcher', () {
      final _FakeDispatcher dispatcher = _FakeDispatcher(
        locales: const <Locale>[
          Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
            countryCode: 'CN',
          ),
        ],
      );
      expect(detectPlatformLocales(dispatcher: dispatcher), 'zh-Hans-CN');
    });

    test('falls back to dispatcher.locale when locales is empty', () {
      final _FakeDispatcher dispatcher = _FakeDispatcher(
        locales: const <Locale>[],
        locale: const Locale('ru'),
      );
      expect(detectPlatformLocales(dispatcher: dispatcher), 'ru');
    });

    test('reads the binding dispatcher when no dispatcher is passed', () {
      final TestWidgetsFlutterBinding binding =
          TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('ja', 'JP'),
      ];
      addTearDown(binding.platformDispatcher.clearLocalesTestValue);
      expect(detectPlatformLocales(), 'ja-JP');
    });

    test('the language tag is BCP-47 (script subtag preserved)', () {
      final _FakeDispatcher dispatcher = _FakeDispatcher(
        locales: const <Locale>[
          Locale.fromSubtags(
            languageCode: 'sr',
            scriptCode: 'Latn',
            countryCode: 'RS',
          ),
        ],
      );
      expect(detectPlatformLocales(dispatcher: dispatcher), 'sr-Latn-RS');
    });
  });

  group('MonacoUnicodeLocaleDetection automatic chain', () {
    test('fromPlatform maps osLocale verbatim and lower-cases _vscode', () {
      final _FakeDispatcher dispatcher = _FakeDispatcher(
        locales: const <Locale>[
          Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
            countryCode: 'CN',
          ),
        ],
      );
      final MonacoUnicodeLocaleDetection detection =
          MonacoUnicodeLocaleDetection.fromPlatform(dispatcher: dispatcher);
      // `_os` = ICU resolvedOptions().locale verbatim (`zh-Hans-CN`).
      expect(detection.osLocale, 'zh-Hans-CN');
      // `_vscode` = platform.language, i.e. the lower-cased chain
      // (`platform.ts:110-111,172`).
      expect(detection.vscodeLocale, 'zh-hans-cn');
    });

    test('resolve prefers an explicit widgetLocale over the chain', () {
      final _FakeDispatcher dispatcher = _FakeDispatcher(
        locales: const <Locale>[Locale('ja')],
      );
      const MonacoUnicodeLocaleDetection explicit =
          MonacoUnicodeLocaleDetection.withLocales(
            osLocale: 'ru',
            vscodeLocale: 'en',
          );
      expect(
        MonacoUnicodeLocaleDetection.resolve(
          widgetLocale: explicit,
          dispatcher: dispatcher,
        ),
        explicit,
      );
      expect(
        MonacoUnicodeLocaleDetection.resolve(dispatcher: dispatcher),
        const MonacoUnicodeLocaleDetection.withLocales(
          osLocale: 'ja',
          vscodeLocale: 'ja',
        ),
      );
    });

    test('resolve falls back to "en" when the dispatcher has no tag', () {
      // `Locale('und')` is Flutter's undetermined locale; the chain treats it
      // as "no tag" like a missing binding -> the documented fallback
      // (`platform.ts:8,110-111,172`), `_vscode` = 'en' and `_os` dropped.
      final _FakeDispatcher empty = _FakeDispatcher(
        locales: const <Locale>[Locale('und')],
      );
      expect(
        MonacoUnicodeLocaleDetection.resolve(dispatcher: empty),
        const MonacoUnicodeLocaleDetection.withLocales(vscodeLocale: 'en'),
      );
    });

    test('detection equality and hashing cover both locale fields', () {
      expect(
        const MonacoUnicodeLocaleDetection.withLocales(
          osLocale: 'ru',
          vscodeLocale: 'ru',
        ),
        const MonacoUnicodeLocaleDetection.withLocales(
          osLocale: 'ru',
          vscodeLocale: 'ru',
        ),
      );
      expect(
        const MonacoUnicodeLocaleDetection.withLocales(
          osLocale: 'ru',
          vscodeLocale: 'ru',
        ),
        isNot(
          const MonacoUnicodeLocaleDetection.withLocales(
            osLocale: 'ja',
            vscodeLocale: 'ru',
          ),
        ),
      );
      expect(
        const MonacoUnicodeLocaleDetection.vscode('en').osLocale,
        isNull,
        reason: 'the vscode-only constructor drops `_os`',
      );
    });
  });

  group('locale -> ambiguous decision (upstream AmbiguousCharacters)', () {
    test('detected `ru` OS locale makes Cyrillic а unambiguous', () {
      // Default `{_os, _vscode}` with no detection: both placeholders drop,
      // `_default` applies and `а` is ambiguous.
      expect(_scan('p${_cyrillicA}ypal').highlights, hasLength(1));
      // Upstream `unicodeHighlighter.ts:166-168` substitutes the OS locale
      // verbatim; `strings.ts:1330` then filters it into the `ru` bucket, so
      // `а` is native and the word is not highlighted.
      expect(_scan('p${_cyrillicA}ypal', osLocale: 'ru').highlights, isEmpty);
    });

    test(
      'a BCP-47 OS locale (zh-Hans-CN) does not match the zh-hans bucket',
      () {
        // U+2018 is ambiguous under `_default` and unambiguous in the `zh-hans`
        // bucket (upstream `strings.ts:1310-1312` matches bucket names
        // exactly, so the `toLanguageTag()` spelling `zh-Hans-CN` from
        // `PlatformDispatcher.locale` falls back to `_default`).
        const String leftQuote = '\u2018';
        expect(_scan('a${leftQuote}b').highlights, hasLength(1));
        expect(
          _scan('a${leftQuote}b', osLocale: 'zh-hans').highlights,
          isEmpty,
        );
        expect(
          _scan('a${leftQuote}b', osLocale: 'zh-Hans-CN').highlights,
          hasLength(1),
        );
      },
    );

    test('a region-tagged OS locale (ru-RU) matches no bucket upstream', () {
      // Upstream `strings.ts:1310-1312`: exact `Object.hasOwn(data, l)` match
      // (case-sensitive), so `ru-RU` is an unknown bucket and `_default` wins;
      // this port keeps that behaviour (`UnicodeAmbiguousCharacters` matches
      // the bucket name exactly, no region/case folding).
      final UnicodeHighlightsResult result = _scan(
        'p${_cyrillicA}ypal',
        osLocale: 'ru-RU',
      );
      expect(result.highlights, hasLength(1));
      final UnicodeAmbiguousReason reason =
          result.highlights.single.reason as UnicodeAmbiguousReason;
      expect(reason.notAmbiguousInLocales, <String>['ru']);
    });

    test('allowedLocales `_os` / `_vscode` resolve from the chain', () {
      final _FakeDispatcher dispatcher = _FakeDispatcher(
        locales: const <Locale>[Locale('ru')],
      );
      final MonacoUnicodeLocaleDetection detection =
          MonacoUnicodeLocaleDetection.fromPlatform(dispatcher: dispatcher);
      expect(
        resolveUnicodeHighlightLocales(const <String>[
          '_os',
          '_vscode',
        ], localeDetection: detection),
        <String>['ru', 'ru'],
      );
    });

    test('allowedLocales explicit entries pass through unchanged', () {
      const MonacoUnicodeLocaleDetection detection =
          MonacoUnicodeLocaleDetection.withLocales(
            osLocale: 'de-DE',
            vscodeLocale: 'en',
          );
      expect(
        resolveUnicodeHighlightLocales(const <String>[
          'fr',
          '_os',
          '_vscode',
        ], localeDetection: detection),
        <String>['fr', 'de-DE', 'en'],
      );
    });

    test('monacoPlatformLanguage applies upstream toLowerCase to _vscode', () {
      expect(
        monacoPlatformLanguage(navigatorLanguage: 'zh-Hans-CN'),
        'zh-hans-cn',
      );
      expect(
        monacoPlatformLanguage(locale: 'ru-RU', navigatorLanguage: 'ja'),
        'ru-ru',
      );
      expect(monacoPlatformLanguage(), 'en');
    });
  });

  group('SemiCodeEditor widget locale wiring', () {
    testWidgets('unicodeHighlightLocale: null uses the binding locale', (
      WidgetTester tester,
    ) async {
      tester.binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('ru'),
      ];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      // `pаypal` would be highlighted under the `en` fallback; with the OS
      // locale `ru` the Cyrillic а is native (upstream `unicodeHighlighter.
      // ts:166-168` -> `AmbiguousCharacters.getInstance`).
      await _pumpEditor(tester, text: 'p${_cyrillicA}ypal');
      expect(_unicodeDecorations(tester), isEmpty);

      // Flip the binding locale the other way: the chain is re-resolved.
      tester.binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('en'),
      ];
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(_unicodeDecorations(tester), hasLength(1));
    });

    testWidgets('an explicit unicodeHighlightLocale wins over the binding', (
      WidgetTester tester,
    ) async {
      tester.binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('ru'),
      ];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      await _pumpEditor(
        tester,
        text: 'p${_cyrillicA}ypal',
        locale: const MonacoUnicodeLocaleDetection.withLocales(
          osLocale: 'en',
          vscodeLocale: 'en',
        ),
      );
      expect(_unicodeDecorations(tester), hasLength(1));
    });

    testWidgets('didChangeLocales rescans when the platform locale changes', (
      WidgetTester tester,
    ) async {
      tester.binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('en'),
      ];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      await _pumpEditor(tester, text: 'p${_cyrillicA}ypal');
      expect(_unicodeDecorations(tester), hasLength(1));

      tester.binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('ru'),
      ];
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(_unicodeDecorations(tester), isEmpty);
    });

    testWidgets('a host-supplied UnicodeHighlighter keeps its own locale', (
      WidgetTester tester,
    ) async {
      tester.binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('ru'),
      ];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      final UnicodeHighlighter host = UnicodeHighlighter(
        osLocale: 'en',
        vscodeLocale: 'en',
      );
      await _pumpEditor(
        tester,
        text: 'p${_cyrillicA}ypal',
        unicodeHighlighter: host,
      );
      expect(_unicodeDecorations(tester), hasLength(1));
    });
  });
}

/// A `PlatformDispatcher` fake exposing only the locale fields
/// `detectPlatformLocales` reads; any other member delegates to
/// [PlatformDispatcher.instance] so the binding's own tests still work.
class _FakeDispatcher implements PlatformDispatcher {
  _FakeDispatcher({required this.locales, this.locale = const Locale('en')});

  @override
  final List<Locale> locales;

  @override
  final Locale locale;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Function.apply(PlatformDispatcher.instance.noSuchMethod, <Object?>[
        invocation,
      ]) ??
      super.noSuchMethod(invocation);
}
