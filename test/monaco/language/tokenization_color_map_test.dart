// Upstream-derived tests for the theme colour table on
// `LanguageTokenizationRegistry` (`setColorMap` / `getColorMap` /
// `getDefaultBackground`) and the `changedColorMap` flag of
// `TokenizationSupportChangedEvent` (MON-F-59).
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `common/languages.ts:2574-2577`: `ITokenizationSupportChangedEvent`
//       `{ changedLanguages: string[]; changedColorMap: boolean; }`;
//   * `common/tokenizationRegistry.ts:26-31`: `handleChange(languageIds)` fires
//       `changedColorMap: false`;
//   * `common/tokenizationRegistry.ts:95-101`: `setColorMap(colorMap)` stores
//       the map, then fires `changedLanguages: Array.from(
//       this._tokenizationSupports.keys())` and `changedColorMap: true`;
//   * `common/tokenizationRegistry.ts:103-105`: `getColorMap()` returns the
//       stored map or null;
//   * `common/tokenizationRegistry.ts:107-112`: `getDefaultBackground()`
//       returns `colorMap[ColorId.DefaultBackground]` only when the map is
//       long enough, else null;
//   * `common/encodedTokenAttributes.ts:29-33`: `ColorId.DefaultForeground = 1`,
//       `ColorId.DefaultBackground = 2` (index 0 is the unset sentinel);
//   * `standalone/browser/standaloneLanguages.ts:374-385`: public
//       `setColorMap(string[] | null)` builds a `Color[]` with index 0 as the
//       `null!` sentinel and lets the theme service call
//       `TokenizationRegistry.setColorMap(colorMap)`
//       (`standaloneThemeService.ts:404,415`;
//       `textMateTokenizationFeatureImpl.ts:357`);
//   * `common/model/tokens/tokenizerSyntaxTokenBackend.ts:51-57`: the token
//       backend resets the store whenever the event names its language, which
//       is why a `changedColorMap: true` event (all supports listed) makes
//       token stores clear and re-tokenize.
//
// The port's themes represent the colour table as `List<String?>` (hex
// strings, index 0 the sentinel), matching `Theme.getColorMap()` and
// `SyntaxHighlighter`'s `colorMap` parameter, so the registry stores that
// shape instead of upstream's `Color[]`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';

/// Stateless tokenizer state for the fake supports below.
class _PlainState extends TokenizerState {
  const _PlainState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _PlainState;

  @override
  bool operator ==(Object other) => other is _PlainState;

  @override
  int get hashCode => 0;
}

/// Whole-line tokenizer tagged with [tag], so replacing a support is
/// observable (not used for colour-map assertions, only to register supports).
class _TagTokenizer extends TokenizationSupport {
  const _TagTokenizer(this.tag);

  final String tag;

  @override
  String get languageId => 'taglang';

  @override
  String get tokenPostfix => 'tag';

  @override
  TokenizerState get initialState => const _PlainState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: tag),
      ],
      endState: state,
    );
  }
}

void main() {
  group(
    'LanguageTokenizationRegistry colour map (upstream TokenizationRegistry)',
    () {
      test('starts without a colour map; getDefaultBackground is null', () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        expect(registry.getColorMap(), isNull);
        expect(registry.getDefaultBackground(), isNull);
      });

      test(
        'setColorMap stores the map before firing changedColorMap: true with '
        'every registered language in registration order',
        () {
          final LanguageTokenizationRegistry registry =
              LanguageTokenizationRegistry();
          final _TagTokenizer alpha = const _TagTokenizer('alpha');
          final _TagTokenizer beta = const _TagTokenizer('beta');
          registry.register('alpha', alpha);
          registry.register('beta', beta);

          final List<TokenizationSupportChangedEvent> events =
              <TokenizationSupportChangedEvent>[];
          List<String?>? mapSeenByListener;
          String? backgroundSeenByListener;
          registry.addChangeListener((TokenizationSupportChangedEvent e) {
            events.add(e);
            mapSeenByListener = registry.getColorMap();
            backgroundSeenByListener = registry.getDefaultBackground();
          });

          const List<String?> colorMap = <String?>[
            null,
            '#112233',
            '#ffffff',
            '#ff0000',
          ];
          registry.setColorMap(colorMap);

          expect(events, hasLength(1));
          expect(events.single.changedColorMap, isTrue);
          // Array.from(this._tokenizationSupports.keys()) — insertion order.
          expect(events.single.changedLanguages, <String>['alpha', 'beta']);
          // `this._colorMap = colorMap;` precedes `_onDidChange.fire(...)`.
          expect(mapSeenByListener, colorMap);
          expect(backgroundSeenByListener, '#ffffff');

          expect(registry.getColorMap(), colorMap);
          expect(registry.getDefaultBackground(), '#ffffff');
          // The colour map is state on the registry, not a support change.
          expect(registry.isRegistered('alpha'), isTrue);
          expect(registry.isRegistered('beta'), isTrue);
          expect(registry.supportFor('alpha'), same(alpha));
          expect(registry.supportFor('beta'), same(beta));
          expect(registry.registeredLanguageIds, <String>{'alpha', 'beta'});
          expect(events.single.toString(), contains('colorMap'));
        },
      );

      test('register/unregister/handleChange fire changedColorMap: false and '
          'leave the colour map untouched', () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        const List<String?> colorMap = <String?>[null, '#111111', '#222222'];
        registry.setColorMap(colorMap);

        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        registry.addChangeListener(events.add);

        registry.register('alpha', const _TagTokenizer('alpha'));
        expect(events, hasLength(1));
        expect(events.last.changedLanguages, <String>['alpha']);
        expect(events.last.changedColorMap, isFalse);

        registry.handleChange(<String>['alpha', 'other']);
        expect(events, hasLength(2));
        expect(events.last.changedLanguages, <String>['alpha', 'other']);
        expect(events.last.changedColorMap, isFalse);

        expect(registry.unregister('alpha'), isA<_TagTokenizer>());
        expect(events, hasLength(3));
        expect(events.last.changedLanguages, <String>['alpha']);
        expect(events.last.changedColorMap, isFalse);

        // Removing nothing does not fire (upstream disposable is a no-op).
        expect(registry.unregister('alpha'), isNull);
        expect(events, hasLength(3));

        expect(registry.getColorMap(), colorMap);
        expect(registry.getDefaultBackground(), '#222222');
      });

      test('setColorMap always fires, even when the same map is set again '
          '(upstream has no equality guard)', () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('alpha', const _TagTokenizer('alpha'));
        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        registry.addChangeListener(events.add);

        const List<String?> colorMap = <String?>[null, '#111111', '#222222'];
        registry.setColorMap(colorMap);
        registry.setColorMap(List<String?>.of(colorMap));
        registry.setColorMap(colorMap);

        expect(events, hasLength(3));
        for (final TokenizationSupportChangedEvent event in events) {
          expect(event.changedColorMap, isTrue);
          expect(event.changedLanguages, <String>['alpha']);
        }
        expect(registry.getColorMap(), colorMap);
      });

      test(
        'setColorMap fires with an empty changedLanguages when no support is '
        'registered, and still sets the map',
        () {
          final LanguageTokenizationRegistry registry =
              LanguageTokenizationRegistry();
          final List<TokenizationSupportChangedEvent> events =
              <TokenizationSupportChangedEvent>[];
          registry.addChangeListener(events.add);

          const List<String?> colorMap = <String?>[null, '#111111', '#222222'];
          registry.setColorMap(colorMap);

          expect(events, hasLength(1));
          expect(events.single.changedLanguages, isEmpty);
          expect(events.single.changedColorMap, isTrue);
          expect(registry.getColorMap(), colorMap);
          expect(registry.getDefaultBackground(), '#222222');
        },
      );

      test(
        'getDefaultBackground follows ColorId.DefaultBackground (index 2) and '
        'requires the map to be long enough',
        () {
          final LanguageTokenizationRegistry registry =
              LanguageTokenizationRegistry();

          registry.setColorMap(<String?>[null, '#111111']);
          expect(registry.getDefaultBackground(), isNull);

          registry.setColorMap(<String?>[null, '#111111', '#222222']);
          expect(registry.getDefaultBackground(), '#222222');

          // A null entry at index 2 is returned as null, like upstream's
          // `return this._colorMap[ColorId.DefaultBackground]`.
          registry.setColorMap(<String?>[null, '#111111', null, '#333333']);
          expect(registry.getDefaultBackground(), isNull);

          // Clearing the map makes both accessors null again.
          registry.setColorMap(null);
          expect(registry.getColorMap(), isNull);
          expect(registry.getDefaultBackground(), isNull);
        },
      );

      test(
        'setColorMap(null) clears the map but still announces the colour-map '
        'change to registered languages',
        () {
          final LanguageTokenizationRegistry registry =
              LanguageTokenizationRegistry()
                ..register('alpha', const _TagTokenizer('alpha'));
          final List<TokenizationSupportChangedEvent> events =
              <TokenizationSupportChangedEvent>[];
          registry.addChangeListener(events.add);

          registry.setColorMap(<String?>[null, '#111111', '#222222']);
          expect(registry.getDefaultBackground(), '#222222');
          registry.setColorMap(null);

          expect(events, hasLength(2));
          expect(events.last.changedColorMap, isTrue);
          expect(events.last.changedLanguages, <String>['alpha']);
          expect(registry.getColorMap(), isNull);
          expect(registry.getDefaultBackground(), isNull);
        },
      );

      test(
        'a colour-map event snapshots listeners: one removed during dispatch '
        'still sees that event, but not later ones',
        () {
          final LanguageTokenizationRegistry registry =
              LanguageTokenizationRegistry()
                ..register('alpha', const _TagTokenizer('alpha'));

          final List<TokenizationSupportChangedEvent> firstEvents =
              <TokenizationSupportChangedEvent>[];
          final List<TokenizationSupportChangedEvent> secondEvents =
              <TokenizationSupportChangedEvent>[];
          void first(TokenizationSupportChangedEvent event) =>
              firstEvents.add(event);
          void second(TokenizationSupportChangedEvent event) {
            secondEvents.add(event);
            registry.removeChangeListener(first);
          }

          registry.addChangeListener(first);
          registry.addChangeListener(second);

          const List<String?> colorMap = <String?>[null, '#111111', '#222222'];
          registry.setColorMap(colorMap);
          expect(firstEvents, hasLength(1));
          expect(secondEvents, hasLength(1));

          registry.setColorMap(colorMap);
          expect(secondEvents, hasLength(2));
          expect(firstEvents, hasLength(1));
        },
      );

      test(
        'a listener added during setColorMap dispatch does not see that event; '
        'it sees the next one',
        () {
          final LanguageTokenizationRegistry registry =
              LanguageTokenizationRegistry()
                ..register('alpha', const _TagTokenizer('alpha'));

          final List<TokenizationSupportChangedEvent> lateEvents =
              <TokenizationSupportChangedEvent>[];
          void late(TokenizationSupportChangedEvent event) =>
              lateEvents.add(event);
          registry.addChangeListener((TokenizationSupportChangedEvent event) {
            registry.addChangeListener(late);
          });

          registry.setColorMap(<String?>[null, '#111111', '#222222']);
          expect(lateEvents, isEmpty);

          registry.setColorMap(<String?>[null, '#333333', '#444444']);
          expect(lateEvents, hasLength(1));
          expect(lateEvents.single.changedColorMap, isTrue);
        },
      );

      test('the colour map is an unmodifiable snapshot independent of the '
          'caller list and of maxTokenizationLineLength overrides', () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('alpha', const _TagTokenizer('alpha'))
              ..setMaxTokenizationLineLengthOverride('alpha', 3);

        final List<String?> callerMap = <String?>[null, '#111111', '#222222'];
        registry.setColorMap(callerMap);
        callerMap[1] = '#999999';
        expect(registry.getColorMap(), <String?>[null, '#111111', '#222222']);
        expect(
          () => registry.getColorMap()!.add('#333333'),
          throwsUnsupportedError,
        );

        // The colour map is orthogonal to the per-language line limit.
        expect(registry.maxTokenizationLineLengthOverrideFor('alpha'), 3);
        expect(registry.maxTokenizationLineLengthFor('alpha'), 3);
        expect(registry.maxTokenizationLineLengthFor('other'), 20000);
      });
    },
  );
}
