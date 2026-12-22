// Upstream-derived tests for `MinimapTokensColorTracker` (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/common/viewModel/minimapTokensColorTracker.ts:13-75`:
//       `getInstance()` (:15-20), constructor (:28-36) builds once then listens
//       to `TokenizationRegistry.onDidChange` and only rebuilds when
//       `e.changedColorMap`; `_updateColorMap` (:38-57) converts each
//       `Color.rgba` to `RGBA8(r, g, b, round(a * 255))`, derives
//       `backgroundIsLight = colorMap[ColorId.DefaultBackground]
//       .getRelativeLuminance() >= 0.5` and fires `onDidChange`;
//       `getColorMap() == null` resets ids 0..2 to `RGBA8.Empty`, sets
//       `backgroundIsLight = true` and returns **without firing** (:40-47 before
//       :56); `getColor` (:59-70) maps ids outside `1..length-1` to
//       `ColorId.DefaultBackground`, a still-missing slot is an error +
//       `RGBA8.Empty`; `backgroundIsLight()` (:72-74);
//   * `editor/common/encodedTokenAttributes.ts:29-33`: `ColorId.None = 0`,
//       `DefaultForeground = 1`, `DefaultBackground = 2`;
//   * `editor/common/core/misc/rgba.ts:12-40`: clamping constructor, `Empty`,
//       `equals`;
//   * `base/common/color.ts:258-260,314-321,367-370,862-940`:
//       `Color.fromHex` = `parseHex(hex) || Color.red`; `_parseHexDigit` maps
//       unknown digits to 0; `#RGB/#RGBA/#RRGGBB/#RRGGBBAA`;
//       `getRelativeLuminance` = `roundFloat(0.2126 R + 0.7152 G + 0.0722 B, 4)`
//       with the sRGB piecewise component; the tracker compares `>= 0.5`;
//   * `editor/common/tokenizationRegistry.ts:95-101`: `setColorMap` stores the
//       table before firing `{ changedLanguages: all supports,
//       changedColorMap: true }` unconditionally.
//
// The port's registry stores `List<String?>` hex (index 0 the sentinel) and
// is per `Monaco` facade, so the tracker is per registry and parses hex with
// the `Color.fromHex` rules; `null` entries (port-only) become `RGBA8.Empty`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';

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

/// Registry with [map] installed before any listener exists.
LanguageTokenizationRegistry _registryWith(List<String?>? map) {
  final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry();
  registry.setColorMap(map);
  return registry;
}

MinimapTokensColorTracker _tracker(LanguageTokenizationRegistry registry) {
  final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(registry);
  addTearDown(tracker.dispose);
  return tracker;
}

void main() {
  group('RGBA8 / Color.fromHex conversion (upstream rgba.ts + color.ts)', () {
    test('hex forms match Color.fromHex and the RGBA8 alpha conversion', () {
      expect(Rgba8.fromHexColor('#ff0000'), Rgba8(255, 0, 0, 255));
      expect(Rgba8.fromHexColor('#112233'), Rgba8(0x11, 0x22, 0x33, 255));
      // #RRGGBBAA: the trailing byte is the alpha, not blended away.
      expect(Rgba8.fromHexColor('#11223380'), Rgba8(0x11, 0x22, 0x33, 0x80));
      expect(Rgba8.fromHexColor('#1122330A'), Rgba8(0x11, 0x22, 0x33, 0x0A));
      // #RGB / #RGBA duplicate the nibbles.
      expect(Rgba8.fromHexColor('#f00'), Rgba8(255, 0, 0, 255));
      expect(Rgba8.fromHexColor('#f008'), Rgba8(255, 0, 0, 0x88));
      // Uppercase and lowercase hex digits both parse.
      expect(Rgba8.fromHexColor('#AbCdEf'), Rgba8(0xAB, 0xCD, 0xEF, 255));
      // `_parseHexDigit` maps an unknown character to 0.
      expect(Rgba8.fromHexColor('#GGGGGG'), Rgba8(0, 0, 0, 255));
      // `Color.fromHex` = `parseHex(hex) || Color.red` for bad shapes.
      expect(Rgba8.fromHexColor(''), Rgba8(255, 0, 0, 255));
      expect(Rgba8.fromHexColor('ff0000'), Rgba8(255, 0, 0, 255));
      expect(Rgba8.fromHexColor('#12345'), Rgba8(255, 0, 0, 255));
    });

    test('null is the port-only "no colour" sentinel -> RGBA8.Empty', () {
      expect(Rgba8.fromHexColor(null), Rgba8.empty);
    });

    test('upstream alpha conversion round-trips every 8-bit alpha byte', () {
      // `round(round(a / 255, 3) * 255)` is the identity on 0..255.
      for (int alpha = 0; alpha <= 255; alpha++) {
        final String hex =
            '#000000${alpha.toRadixString(16).padLeft(2, '0').toUpperCase()}';
        expect(Rgba8.fromHexColor(hex).a, alpha, reason: hex);
      }
    });

    test('constructor clamps channels like RGBA8._clamp; argb packs', () {
      expect(Rgba8(300, -5, 128, 999), Rgba8(255, 0, 128, 255));
      expect(Rgba8(-1, 256, 0, 0), Rgba8(0, 255, 0, 0));
      expect(Rgba8(0x12, 0x34, 0x56, 0x78).argb, 0x78123456);
      expect(Rgba8.empty.argb, 0);
      expect(Rgba8.empty.isEmpty, isTrue);
      expect(Rgba8(0, 0, 0, 1).isEmpty, isFalse);
      expect(Rgba8(1, 2, 3, 4).equals(Rgba8(1, 2, 3, 4)), isTrue);
      expect(Rgba8(1, 2, 3, 4).equals(Rgba8(1, 2, 3, 5)), isFalse);
    });

    test('relative luminance matches upstream getRelativeLuminance', () {
      // Values computed with `roundFloat(0.2126 R + 0.7152 G + 0.0722 B, 4)`.
      expect(relativeLuminanceOf(Rgba8(255, 255, 255, 255)), 1.0);
      expect(relativeLuminanceOf(Rgba8(0, 0, 0, 255)), 0.0);
      expect(relativeLuminanceOf(Rgba8(0xBC, 0xBC, 0xBC, 255)), 0.5029);
      expect(relativeLuminanceOf(Rgba8(0xBB, 0xBB, 0xBB, 255)), 0.4969);
      expect(relativeLuminanceOf(Rgba8(0x1E, 0x1E, 0x1E, 255)), 0.013);
      // Alpha is ignored by Color.getRelativeLuminance.
      expect(
        relativeLuminanceOf(Rgba8(255, 255, 255, 0)),
        relativeLuminanceOf(Rgba8(255, 255, 255, 255)),
      );
    });
  });

  group('MinimapTokensColorTracker (upstream minimapTokensColorTracker.ts)', () {
    test('builds RGBA8 colours from the current registry map', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#FF0000',
        '#FFFFFF',
        '#00FF0080',
        '#0000FF',
      ]);
      final MinimapTokensColorTracker tracker = _tracker(registry);

      expect(tracker.colors, hasLength(5));
      expect(tracker.getColor(ColorId.none), Rgba8(255, 255, 255, 255));
      expect(
        tracker.getColor(ColorId.defaultForeground),
        Rgba8(255, 0, 0, 255),
      );
      expect(
        tracker.getColor(ColorId.defaultBackground),
        Rgba8(255, 255, 255, 255),
      );
      // `RGBA8(r, g, b, Math.round(source.a * 255))`: alpha byte preserved.
      expect(tracker.getColor(3), Rgba8(0, 255, 0, 0x80));
      expect(tracker.getColor(4), Rgba8(0, 0, 255, 255));
      // Out-of-range / negative ids resolve to DefaultBackground (id 2).
      expect(tracker.getColor(5), Rgba8(255, 255, 255, 255));
      expect(tracker.getColor(99), Rgba8(255, 255, 255, 255));
      expect(tracker.getColor(-1), Rgba8(255, 255, 255, 255));
      expect(tracker.backgroundIsLight(), isTrue);
      expect(tracker.revision, 1);
    });

    test('a null map builds RGBA8.Empty for ids 0..2 and is light', () {
      final LanguageTokenizationRegistry registry = _registryWith(null);
      final MinimapTokensColorTracker tracker = _tracker(registry);

      expect(tracker.colors, hasLength(3));
      expect(tracker.colors, everyElement(Rgba8.empty));
      expect(tracker.getColor(0), Rgba8.empty);
      expect(tracker.getColor(1), Rgba8.empty);
      expect(tracker.getColor(2), Rgba8.empty);
      expect(tracker.getColor(3), Rgba8.empty);
      expect(tracker.getColor(99), Rgba8.empty);
      expect(tracker.backgroundIsLight(), isTrue);
    });

    test('a map shorter than three entries has no default background', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#123456',
      ]);
      final MinimapTokensColorTracker tracker = _tracker(registry);

      expect(tracker.getColor(1), Rgba8(0x12, 0x34, 0x56, 255));
      // `_colors` has indices 0..1; id 2 is missing upstream (bug error ->
      // RGBA8.Empty); port tolerance returns Empty without reporting.
      expect(tracker.getColor(2), Rgba8.empty);
      expect(tracker.getColor(99), Rgba8.empty);
      // No ColorId.DefaultBackground entry: upstream cannot compute a
      // luminance; the port falls back to the no-map value (light).
      expect(tracker.backgroundIsLight(), isTrue);
    });

    test('backgroundIsLight uses DefaultBackground luminance >= 0.5', () {
      Rgba8 backgroundOf(String hex) {
        final LanguageTokenizationRegistry registry = _registryWith(<String?>[
          null,
          '#FF0000',
          hex,
        ]);
        return _tracker(registry).getColor(ColorId.defaultBackground);
      }

      bool isLightFor(String hex) {
        final LanguageTokenizationRegistry registry = _registryWith(<String?>[
          null,
          '#FF0000',
          hex,
        ]);
        return _tracker(registry).backgroundIsLight();
      }

      expect(backgroundOf('#FFFFFE'), Rgba8(255, 255, 254, 255));
      expect(isLightFor('#FFFFFF'), isTrue);
      expect(isLightFor('#FFFFFE'), isTrue); // vs editor background
      expect(isLightFor('#BCBCBC'), isTrue); // luminance 0.5029 after rounding
      expect(isLightFor('#BBBBBB'), isFalse); // luminance 0.4969
      expect(isLightFor('#1E1E1E'), isFalse); // vs-dark editor background
      expect(isLightFor('#000000'), isFalse);
      expect(isLightFor('#808080'), isFalse);
      // Luminance ignores alpha; #FFFFFF00 still reads white.
      expect(isLightFor('#FFFFFF00'), isTrue);
      // Only ColorId.DefaultBackground (index 2) decides, not foreground.
      expect(isLightFor('#FFFFFF'), isTrue);
      final LanguageTokenizationRegistry swapped = _registryWith(<String?>[
        null,
        '#FFFFFF',
        '#000000',
      ]);
      expect(_tracker(swapped).backgroundIsLight(), isFalse);
    });

    test('changedColorMap rebuilds the table and notifies', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#FF0000',
        '#FFFFFF',
      ]);
      final MinimapTokensColorTracker tracker = _tracker(registry);
      int notifications = 0;
      tracker.addListener(() => notifications++);

      registry.setColorMap(<String?>[null, '#0000FF', '#000000', '#00FF00']);

      expect(notifications, 1);
      expect(tracker.getColor(1), Rgba8(0, 0, 255, 255));
      expect(tracker.getColor(2), Rgba8(0, 0, 0, 255));
      expect(tracker.getColor(3), Rgba8(0, 255, 0, 255));
      expect(tracker.getColor(4), Rgba8(0, 0, 0, 255));
      expect(tracker.backgroundIsLight(), isFalse);
      expect(tracker.revision, 2);

      registry.setColorMap(<String?>[null, '#00FF00', '#FFFFFF']);
      expect(notifications, 2);
      expect(tracker.backgroundIsLight(), isTrue);
      expect(tracker.getColor(1), Rgba8(0, 255, 0, 255));
      expect(tracker.revision, 3);
    });

    test('changedLanguages-only events neither rebuild colours nor notify', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#FF0000',
        '#FFFFFF',
      ]);
      final MinimapTokensColorTracker tracker = _tracker(registry);
      int notifications = 0;
      tracker.addListener(() => notifications++);

      // `handleChange` -> changedLanguages, changedColorMap: false.
      registry.handleChange(<String>['json']);
      // `register` -> changedLanguages: ['json'], changedColorMap: false.
      registry.register('json', const _TagTokenizer('json'));
      // `unregister` -> changedLanguages: ['json'], changedColorMap: false.
      registry.unregister('json');

      expect(notifications, 0);
      expect(tracker.revision, 1);
      expect(tracker.getColor(1), Rgba8(255, 0, 0, 255));
      expect(tracker.getColor(2), Rgba8(255, 255, 255, 255));
      expect(tracker.backgroundIsLight(), isTrue);
    });

    test('setting the same map again rebuilds and notifies (unconditional)', () {
      const List<String?> map = <String?>[null, '#FF0000', '#FFFFFF'];
      final LanguageTokenizationRegistry registry = _registryWith(map);
      final MinimapTokensColorTracker tracker = _tracker(registry);
      int notifications = 0;
      tracker.addListener(() => notifications++);

      registry.setColorMap(map);

      // Upstream `_updateColorMap` has no equality check and fires every time.
      expect(notifications, 1);
      expect(tracker.revision, 2);
    });

    test('a null map resets the table WITHOUT firing onDidChange', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#FF0000',
        '#FFFFFF',
      ]);
      final MinimapTokensColorTracker tracker = _tracker(registry);
      int notifications = 0;
      tracker.addListener(() => notifications++);

      registry.setColorMap(null);

      // Upstream `_updateColorMap` returns at :46 before `_onDidChange.fire`
      // at :56: colours/background reset, but no onDidChange fires.
      expect(notifications, 0);
      expect(tracker.revision, 2);
      expect(tracker.colors, hasLength(3));
      expect(tracker.colors, everyElement(Rgba8.empty));
      expect(tracker.backgroundIsLight(), isTrue);

      // A following real map rebuilds and notifies as usual.
      registry.setColorMap(<String?>[null, '#00FF00', '#000000']);
      expect(notifications, 1);
      expect(tracker.getColor(1), Rgba8(0, 255, 0, 255));
      expect(tracker.backgroundIsLight(), isFalse);
    });

    test('event ordering: setColorMap stores the map before listeners run; '
        'the tracker rebuilds at its own listener position', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#FF0000',
        '#FFFFFF',
      ]);
      final List<String> observed = <String>[];
      MinimapTokensColorTracker? tracker;
      // Registered before the tracker: sees the map already stored but the
      // tracker's table still from the previous event.
      registry.addChangeListener((TokenizationSupportChangedEvent event) {
        if (!event.changedColorMap) return;
        expect(registry.getColorMap()![1], '#0000FF');
        observed.add('before:${_rgba(tracker!.getColor(1))}');
      });
      tracker = _tracker(registry);
      // Registered after the tracker: sees the rebuilt table.
      registry.addChangeListener((TokenizationSupportChangedEvent event) {
        if (!event.changedColorMap) return;
        expect(event.changedLanguages, <String>['beta', 'alpha']);
        observed.add('after:${_rgba(tracker!.getColor(1))}');
      });
      registry.register('beta', const _TagTokenizer('beta'));
      registry.register('alpha', const _TagTokenizer('alpha'));
      observed.clear();

      registry.setColorMap(<String?>[null, '#0000FF', '#000000']);

      expect(observed, <String>['before:255,0,0,255', 'after:0,0,255,255']);
    });

    test('dispose detaches the registry listener and is idempotent', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#FF0000',
        '#FFFFFF',
      ]);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      int notifications = 0;
      tracker.addListener(() => notifications++);
      expect(registry.hasChangeListeners, isTrue);

      tracker.dispose();
      expect(tracker.isDisposed, isTrue);
      expect(registry.hasChangeListeners, isFalse);

      registry.setColorMap(<String?>[null, '#00FF00', '#000000']);
      expect(notifications, 0);
      expect(tracker.revision, 1);
      expect(tracker.getColor(1), Rgba8(255, 0, 0, 255));
      expect(tracker.backgroundIsLight(), isTrue);

      // Disposing again is a no-op, not a ChangeNotifier assertion.
      tracker.dispose();
      expect(tracker.isDisposed, isTrue);
    });

    test('dispose leaves other registry listeners attached', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#FF0000',
        '#FFFFFF',
      ]);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      int other = 0;
      registry.addChangeListener((_) => other++);

      tracker.dispose();

      expect(registry.hasChangeListeners, isTrue);
      registry.setColorMap(<String?>[null, '#0000FF', '#FFFFFF']);
      expect(other, 1);
    });

    test(
      'forRegistry is the per-registry singleton (upstream getInstance)',
      () {
        final LanguageTokenizationRegistry first = _registryWith(<String?>[
          null,
          '#FF0000',
          '#FFFFFF',
        ]);
        final LanguageTokenizationRegistry second = _registryWith(<String?>[
          null,
          '#00FF00',
          '#000000',
        ]);
        final MinimapTokensColorTracker a =
            MinimapTokensColorTracker.forRegistry(first);
        final MinimapTokensColorTracker b =
            MinimapTokensColorTracker.forRegistry(first);
        final MinimapTokensColorTracker c =
            MinimapTokensColorTracker.forRegistry(second);
        addTearDown(a.dispose);
        addTearDown(c.dispose);

        expect(identical(a, b), isTrue);
        expect(identical(a, c), isFalse);
        expect(first.hasChangeListeners, isTrue);
        expect(second.hasChangeListeners, isTrue);
        expect(a.getColor(1), Rgba8(255, 0, 0, 255));
        expect(c.getColor(1), Rgba8(0, 255, 0, 255));

        // Disposing the shared instance detaches it; the next forRegistry call
        // creates a fresh tracker from the registry's current map.
        a.dispose();
        expect(first.hasChangeListeners, isFalse);
        final MinimapTokensColorTracker d =
            MinimapTokensColorTracker.forRegistry(first);
        addTearDown(d.dispose);
        expect(identical(d, a), isFalse);
        expect(d.isDisposed, isFalse);
        expect(d.getColor(1), Rgba8(255, 0, 0, 255));
        expect(first.hasChangeListeners, isTrue);
      },
    );
  });
}

String _rgba(Rgba8 color) => '${color.r},${color.g},${color.b},${color.a}';
