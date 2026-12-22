// Upstream-derived tests for the `DecorationsOverviewRuler` settings and
// `changedColorMap` invalidation model (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0)
// `editor/browser/viewParts/overviewRuler/decorationsOverviewRuler.ts`:
//   * `class Settings` :22-212 — fields from configuration/theme; cursor
//     colours via `Color.transparent(0.7)` (:56-61); `backgroundColor` =
//     `theme.getColor(editorOverviewRulerBackground)` else, when the minimap is
//     enabled on the right, `TokenizationRegistry.getDefaultBackground()`,
//     else null (:68-81); canvas sizes `(dom * pixelRatio) | 0` unless lanes
//     are 0 (:92-101); `_initLanes` (:103-183); `equals` (:190-212) does not
//     compare `x`/`w`;
//   * constructor :259-264 — `_updateSettings(false)`, then
//     `TokenizationRegistry.onDidChange(e => { if (e.changedColorMap)
//     this._updateSettings(true); })`;
//   * `dispose` :270-273 — detaches that listener;
//   * `_updateSettings(renderNow)` :275-295 — rebuild, return false when
//     `equals`, else adopt and, if `renderNow`, `_render()` immediately;
//   * `_markRenderingIsNeeded`/`_markRenderingIsMaybeNeeded` :300-308 and the
//     view-event handlers :310-342;
//   * `render()` clears `_actualShouldRender = ShouldRenderValue.NotNeeded`
//     :357.
//
// The port has no canvas overview ruler widget yet (its scrollbar only draws
// marker ticks), so the tests target the pure model: settings computation,
// lane geometry, and the changedColorMap/theme/configuration invalidation
// state machine. The port's colours are ARGB ints and its registry stores hex
// strings (`TokenizationRegistry.getDefaultBackground()` is `String?`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/decorations_overview_ruler.dart';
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
  const _TagTokenizer();

  @override
  String get languageId => 'json';

  @override
  String get tokenPostfix => 'json';

  @override
  TokenizerState get initialState => const _PlainState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: 'text'),
      ],
      endState: state,
    );
  }
}

DecorationsOverviewRulerConfiguration _config({
  double lineHeight = 20,
  double pixelRatio = 1,
  int overviewRulerLanes = 3,
  bool renderBorder = true,
  int? editorOverviewRulerBorder,
  bool hideCursor = false,
  int? editorCursorForeground,
  int? editorMultiCursorPrimaryForeground,
  int? editorMultiCursorSecondaryForeground,
  OverviewRulerThemeType themeType = OverviewRulerThemeType.light,
  int? editorOverviewRulerBackground,
  bool minimapEnabled = false,
  bool minimapOnRight = true,
  double top = 0,
  double right = 0,
  double domWidth = 14,
  double domHeight = 200,
}) => DecorationsOverviewRulerConfiguration(
  lineHeight: lineHeight,
  pixelRatio: pixelRatio,
  overviewRulerLanes: overviewRulerLanes,
  renderBorder: renderBorder,
  editorOverviewRulerBorder: editorOverviewRulerBorder,
  hideCursor: hideCursor,
  editorCursorForeground: editorCursorForeground,
  editorMultiCursorPrimaryForeground: editorMultiCursorPrimaryForeground,
  editorMultiCursorSecondaryForeground: editorMultiCursorSecondaryForeground,
  themeType: themeType,
  editorOverviewRulerBackground: editorOverviewRulerBackground,
  minimapEnabled: minimapEnabled,
  minimapOnRight: minimapOnRight,
  top: top,
  right: right,
  domWidth: domWidth,
  domHeight: domHeight,
);

DecorationsOverviewRulerSettings _settings(
  DecorationsOverviewRulerConfiguration configuration, {
  String? defaultBackgroundHex = '#FFFFFF',
}) => DecorationsOverviewRulerSettings.compute(
  configuration: configuration,
  defaultBackgroundHex: defaultBackgroundHex,
);

LanguageTokenizationRegistry _registryWith(List<String?>? map) {
  final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry();
  registry.setColorMap(map);
  return registry;
}

void main() {
  group('DecorationsOverviewRulerSettings (upstream Settings)', () {
    test('backgroundColor: theme colour wins, then minimap-right default '
        'background, else null', () {
      final DecorationsOverviewRulerConfiguration base = _config(
        minimapEnabled: true,
      );
      // Theme editorOverviewRulerBackground wins over the token default.
      expect(
        _settings(
          _config(
            minimapEnabled: true,
            editorOverviewRulerBackground: 0xFF123456,
          ),
          defaultBackgroundHex: '#FFFFFE',
        ).backgroundColor,
        0xFF123456,
      );
      // No theme colour: minimap enabled on the right -> registry default bg
      // (`TokenizationRegistry.getDefaultBackground()`, ColorId 2).
      expect(
        _settings(base, defaultBackgroundHex: '#FFFFFE').backgroundColor,
        0xFFFFFFFE,
      );
      expect(
        _settings(base, defaultBackgroundHex: '#12345680').backgroundColor,
        0x80123456,
      );
      // Minimap disabled, or enabled on the left, or right with no minimap:
      // null (the ruler does not paint a background).
      expect(
        _settings(
          _config(minimapEnabled: false),
          defaultBackgroundHex: '#FFFFFE',
        ).backgroundColor,
        isNull,
      );
      expect(
        _settings(
          _config(minimapEnabled: true, minimapOnRight: false),
          defaultBackgroundHex: '#FFFFFE',
        ).backgroundColor,
        isNull,
      );
      // No colour map / no DefaultBackground entry -> null.
      expect(
        _settings(base, defaultBackgroundHex: null).backgroundColor,
        isNull,
      );
    });

    test(
      'cursor colours are theme colours transparent(0.7); missing -> null',
      () {
        final DecorationsOverviewRulerSettings settings = _settings(
          _config(
            editorCursorForeground: 0xFF0000FF,
            editorMultiCursorPrimaryForeground: 0x80FF0000,
            editorMultiCursorSecondaryForeground: 0xFF00FF00,
          ),
        );

        // alpha = round(round((a / 255) * 0.7, 3) * 255)
        expect(settings.cursorColorSingle, 0xB30000FF);
        expect(settings.cursorColorPrimary, 0x5AFF0000);
        expect(settings.cursorColorSecondary, 0xB300FF00);

        final DecorationsOverviewRulerSettings missing = _settings(_config());
        expect(missing.cursorColorSingle, isNull);
        expect(missing.cursorColorPrimary, isNull);
        expect(missing.cursorColorSecondary, isNull);
      },
    );

    test(
      'copies options and theme fields; border colour is the theme ARGB',
      () {
        final DecorationsOverviewRulerSettings settings = _settings(
          _config(
            lineHeight: 22,
            pixelRatio: 2,
            overviewRulerLanes: 2,
            renderBorder: false,
            editorOverviewRulerBorder: 0x4C7F7F7F,
            hideCursor: true,
            themeType: OverviewRulerThemeType.hcDark,
            top: 3,
            right: 5,
            domWidth: 15,
            domHeight: 100,
          ),
        );

        expect(settings.lineHeight, 22);
        expect(settings.pixelRatio, 2);
        expect(settings.overviewRulerLanes, 2);
        expect(settings.renderBorder, isFalse);
        expect(settings.borderColor, 0x4C7F7F7F);
        expect(settings.hideCursor, isTrue);
        expect(settings.themeType, OverviewRulerThemeType.hcDark);
        expect(settings.top, 3);
        expect(settings.right, 5);
        expect(settings.domWidth, 15);
        expect(settings.domHeight, 100);
        expect(settings.canvasWidth, 30);
        expect(settings.canvasHeight, 200);
      },
    );

    test('theme type helper maps the port theme flags to upstream types', () {
      expect(
        OverviewRulerThemeType.fromTheme(isDark: false, isHighContrast: false),
        OverviewRulerThemeType.light,
      );
      expect(
        OverviewRulerThemeType.fromTheme(isDark: true, isHighContrast: false),
        OverviewRulerThemeType.dark,
      );
      expect(
        OverviewRulerThemeType.fromTheme(isDark: false, isHighContrast: true),
        OverviewRulerThemeType.hcLight,
      );
      expect(
        OverviewRulerThemeType.fromTheme(isDark: true, isHighContrast: true),
        OverviewRulerThemeType.hcDark,
      );
      expect(OverviewRulerThemeType.hcDark.upstreamName, 'hcDark');
    });

    test(
      '_initLanes: 3 lanes split remaining width into left/center/right',
      () {
        // canvasWidth = floor(15 * 2) = 30; remaining = 30 - 1 = 29;
        // left = floor(29/3) = 9; right = 9; center = 29 - 9 - 9 = 11.
        final DecorationsOverviewRulerSettings settings = _settings(
          _config(domWidth: 15, pixelRatio: 2, overviewRulerLanes: 3),
        );
        expect(settings.canvasWidth, 30);
        expect(settings.canvasHeight, 400);
        expect(settings.x, <int>[0, 1, 10, 1, 21, 1, 10, 1]);
        expect(settings.w, <int>[0, 9, 11, 20, 9, 29, 20, 29]);
      },
    );

    test('_initLanes: 2 lanes split left/right at the midpoint', () {
      final DecorationsOverviewRulerSettings settings = _settings(
        _config(domWidth: 15, pixelRatio: 1, overviewRulerLanes: 2),
      );
      expect(settings.canvasWidth, 15);
      expect(settings.x, <int>[0, 1, 1, 1, 8, 1, 1, 1]);
      expect(settings.w, <int>[0, 7, 7, 7, 7, 14, 14, 14]);
    });

    test('_initLanes: one lane covers the whole canvas; 0 lanes is 0x0', () {
      final DecorationsOverviewRulerSettings one = _settings(
        _config(domWidth: 15, pixelRatio: 1, overviewRulerLanes: 1),
      );
      expect(one.canvasWidth, 15);
      expect(one.x, <int>[0, 1, 1, 1, 1, 1, 1, 1]);
      expect(one.w, <int>[0, 14, 14, 14, 14, 14, 14, 14]);

      // Lanes 0: canvas sizes are zero; `_initLanes(1, 0, 0)` still computes
      // remainingWidth = -1 in upstream, so the single lane width is -1.
      final DecorationsOverviewRulerSettings off = _settings(
        _config(domWidth: 15, pixelRatio: 2, overviewRulerLanes: 0),
      );
      expect(off.canvasWidth, 0);
      expect(off.canvasHeight, 0);
      expect(off.w[1], -1);
    });

    test('canvas sizes truncate like (dom * pixelRatio) | 0', () {
      final DecorationsOverviewRulerSettings settings = _settings(
        _config(domWidth: 14.9, pixelRatio: 1.5, domHeight: 7.3),
      );
      // (14.9 * 1.5) = 22.35 -> 22; (7.3 * 1.5) = 10.95 -> 10.
      expect(settings.canvasWidth, 22);
      expect(settings.canvasHeight, 10);
    });

    test('equals follows upstream Settings.equals (x/w not compared)', () {
      final DecorationsOverviewRulerConfiguration config = _config(
        minimapEnabled: true,
        editorOverviewRulerBorder: 0x4C7F7F7F,
        editorCursorForeground: 0xFF000000,
      );
      final DecorationsOverviewRulerSettings a = _settings(config);
      final DecorationsOverviewRulerSettings b = _settings(config);
      expect(a.equals(b), isTrue);

      // backgroundColor differs.
      expect(
        a.equals(_settings(config, defaultBackgroundHex: '#FFFFFE')),
        isFalse,
      );
      // Each compared theme/option field changes equality.
      expect(
        a.equals(
          _settings(
            _config(
              minimapEnabled: true,
              editorOverviewRulerBackground: 0xFF000000,
              editorOverviewRulerBorder: 0x4C7F7F7F,
              editorCursorForeground: 0xFF000000,
            ),
          ),
        ),
        isFalse,
      );
      expect(
        a.equals(
          _settings(
            _config(
              minimapEnabled: true,
              editorOverviewRulerBorder: 0x00FFFFFF,
              editorCursorForeground: 0xFF000000,
            ),
          ),
        ),
        isFalse,
      );
      expect(
        a.equals(
          _settings(
            _config(
              minimapEnabled: true,
              editorOverviewRulerBorder: 0x4C7F7F7F,
              editorCursorForeground: 0xFF000001,
            ),
          ),
        ),
        isFalse,
      );
      expect(
        a.equals(
          _settings(
            _config(
              minimapEnabled: true,
              themeType: OverviewRulerThemeType.dark,
              editorOverviewRulerBorder: 0x4C7F7F7F,
              editorCursorForeground: 0xFF000000,
            ),
          ),
        ),
        isFalse,
      );
      expect(
        a.equals(
          _settings(
            _config(
              minimapEnabled: true,
              overviewRulerLanes: 2,
              editorOverviewRulerBorder: 0x4C7F7F7F,
              editorCursorForeground: 0xFF000000,
            ),
          ),
        ),
        isFalse,
      );
      expect(
        a.equals(
          _settings(
            _config(
              minimapEnabled: true,
              pixelRatio: 2,
              editorOverviewRulerBorder: 0x4C7F7F7F,
              editorCursorForeground: 0xFF000000,
            ),
          ),
        ),
        isFalse,
      );
      expect(
        a.equals(
          _settings(
            _config(
              minimapEnabled: true,
              hideCursor: true,
              editorOverviewRulerBorder: 0x4C7F7F7F,
              editorCursorForeground: 0xFF000000,
            ),
          ),
        ),
        isFalse,
      );
    });
  });

  group('DecorationsOverviewRulerModel (changedColorMap / invalidation)', () {
    test('builds initial settings then subscribes to the registry', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFE',
      ]);
      int reads = 0;
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () {
          reads++;
          return _config(minimapEnabled: true);
        },
      );
      addTearDown(model.dispose);

      expect(reads, 1);
      expect(model.settings, isNotNull);
      expect(model.settings!.backgroundColor, 0xFFFFFFFE);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
      expect(model.renderRevision, 0);
      expect(model.isDisposed, isFalse);
      expect(registry.hasChangeListeners, isTrue);
    });

    test('changedColorMap recomputes settings and renders now '
        '(_updateSettings(true) -> _render)', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      DecorationsOverviewRulerConfiguration config = _config(
        minimapEnabled: true,
      );
      int reads = 0;
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () {
          reads++;
          return config;
        },
      );
      addTearDown(model.dispose);
      int notifications = 0;
      model.addListener(() => notifications++);
      expect(model.settings!.backgroundColor, 0xFFFFFFFF);

      registry.setColorMap(<String?>[null, '#112233', '#000000']);

      expect(reads, 2);
      expect(model.settings!.backgroundColor, 0xFF000000);
      // Upstream `_updateSettings(true)` calls `_render()` immediately: the
      // pending state is cleared and the render happened now.
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
      expect(model.renderRevision, 1);
      expect(notifications, 1);
    });

    test('changedLanguages-only events do not even recompute settings', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      int reads = 0;
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () {
          reads++;
          return _config(minimapEnabled: true);
        },
      );
      addTearDown(model.dispose);
      int notifications = 0;
      model.addListener(() => notifications++);

      registry.register('json', const _TagTokenizer());
      registry.handleChange(<String>['json']);
      registry.unregister('json');

      expect(reads, 1);
      expect(notifications, 0);
      expect(model.renderRevision, 0);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
      expect(model.settings!.backgroundColor, 0xFFFFFFFF);
    });

    test('changedColorMap with equal settings does not render or notify', () {
      // Theme colour wins over the default background, so a default-background
      // change leaves every Settings field equal.
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      int reads = 0;
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () {
          reads++;
          return _config(
            minimapEnabled: true,
            editorOverviewRulerBackground: 0xFFABCDEF,
          );
        },
      );
      addTearDown(model.dispose);
      int notifications = 0;
      model.addListener(() => notifications++);

      registry.setColorMap(<String?>[null, '#112233', '#000000']);

      expect(reads, 2); // `new Settings(...)` ran...
      expect(model.settings!.backgroundColor, 0xFFABCDEF); // ...and matched
      expect(model.renderRevision, 0); // equals -> no _render()
      expect(notifications, 0);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
    });

    test('setColorMap same map again recomputes but does not render '
        '(Settings.equals short-circuit)', () {
      const List<String?> map = <String?>[null, '#112233', '#FFFFFF'];
      final LanguageTokenizationRegistry registry = _registryWith(map);
      int reads = 0;
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () {
          reads++;
          return _config(minimapEnabled: true);
        },
      );
      addTearDown(model.dispose);
      int notifications = 0;
      model.addListener(() => notifications++);

      registry.setColorMap(map);

      expect(reads, 2);
      expect(model.renderRevision, 0);
      expect(notifications, 0);
    });

    test('minimap disabled/left ignores default-background changes', () {
      for (final DecorationsOverviewRulerConfiguration config
          in <DecorationsOverviewRulerConfiguration>[
            _config(minimapEnabled: false),
            _config(minimapEnabled: true, minimapOnRight: false),
          ]) {
        final LanguageTokenizationRegistry registry = _registryWith(<String?>[
          null,
          '#112233',
          '#FFFFFF',
        ]);
        int reads = 0;
        final DecorationsOverviewRulerModel model =
            DecorationsOverviewRulerModel(
              registry: registry,
              readConfiguration: () {
                reads++;
                return config;
              },
            );
        addTearDown(model.dispose);

        registry.setColorMap(<String?>[null, '#112233', '#000000']);

        expect(reads, 2);
        expect(model.settings!.backgroundColor, isNull);
        expect(model.renderRevision, 0);
      }
    });

    test('onConfigurationChanged: _updateSettings(false) then mark needed', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFE',
      ]);
      DecorationsOverviewRulerConfiguration config = _config();
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () => config,
      );
      addTearDown(model.dispose);
      int notifications = 0;
      model.addListener(() => notifications++);
      expect(model.settings!.backgroundColor, isNull);

      // Configuration change (minimap appears on the right).
      config = _config(minimapEnabled: true);
      expect(model.onConfigurationChanged(), isTrue);
      expect(model.settings!.backgroundColor, 0xFFFFFFFE);
      expect(model.renderState, OverviewRulerRenderState.needed);
      expect(model.renderRevision, 0); // not rendered now; marked needed
      expect(notifications, 1);

      // Same configuration again: `_updateSettings(false)` returns false, so
      // the handler returns false and does not mark.
      expect(model.onConfigurationChanged(), isFalse);
      expect(model.renderState, OverviewRulerRenderState.needed);
      expect(notifications, 1);

      // The view's render consumes the pending request (upstream render()).
      expect(model.takeRenderRequest(), isTrue);
      expect(model.renderRevision, 1);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
      expect(notifications, 2);
      expect(model.takeRenderRequest(), isFalse);
    });

    test('onThemeChanged: recompute settings; mark needed only on change', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      DecorationsOverviewRulerConfiguration config = _config(
        minimapEnabled: true,
      );
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () => config,
      );
      addTearDown(model.dispose);

      expect(model.onThemeChanged(), isFalse);

      config = _config(
        minimapEnabled: true,
        editorOverviewRulerBackground: 0xFF102030,
        editorCursorForeground: 0xFFFF0000,
      );
      expect(model.onThemeChanged(), isTrue);
      expect(model.settings!.backgroundColor, 0xFF102030);
      expect(model.settings!.cursorColorSingle, 0xB3FF0000);
      expect(model.renderState, OverviewRulerRenderState.needed);

      expect(model.onThemeChanged(), isFalse);
    });

    test('view event handlers mirror upstream mark-needed/maybe logic', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () => _config(minimapEnabled: true),
      );
      addTearDown(model.dispose);
      int notifications = 0;
      model.addListener(() => notifications++);

      // onDecorationsChanged: only affectsOverviewRuler marks Maybe.
      expect(model.onDecorationsChanged(affectsOverviewRuler: false), isFalse);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
      expect(notifications, 0);
      expect(model.onDecorationsChanged(affectsOverviewRuler: true), isTrue);
      expect(model.renderState, OverviewRulerRenderState.maybe);
      expect(notifications, 1);

      // onCursorStateChanged always marks Maybe.
      expect(model.onCursorStateChanged(), isTrue);
      expect(model.renderState, OverviewRulerRenderState.maybe);
      expect(notifications, 2);

      // onFlushed / onZonesChanged mark Needed.
      expect(model.onFlushed(), isTrue);
      expect(model.renderState, OverviewRulerRenderState.needed);
      expect(model.onZonesChanged(), isTrue);
      expect(model.renderState, OverviewRulerRenderState.needed);

      // onScrollChanged only marks when the scroll height changed.
      expect(model.onScrollChanged(scrollHeightChanged: false), isFalse);
      expect(model.renderState, OverviewRulerRenderState.needed);
      expect(model.onScrollChanged(scrollHeightChanged: true), isTrue);
      expect(model.renderState, OverviewRulerRenderState.needed);

      // A Maybe mark following Needed downgrades it upstream
      // (`_markRenderingIsMaybeNeeded` assigns unconditionally).
      expect(model.onCursorStateChanged(), isTrue);
      expect(model.renderState, OverviewRulerRenderState.maybe);

      // In-flight render requested from the view: clears state, bumps the
      // revision and notifies.
      final int before = model.renderRevision;
      expect(model.takeRenderRequest(), isTrue);
      expect(model.renderRevision, before + 1);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
    });

    test('a changedColorMap during a pending Maybe render renders now and '
        'clears the pending flag', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () => _config(minimapEnabled: true),
      );
      addTearDown(model.dispose);

      expect(model.onCursorStateChanged(), isTrue);
      expect(model.renderState, OverviewRulerRenderState.maybe);

      registry.setColorMap(<String?>[null, '#112233', '#000000']);

      expect(model.settings!.backgroundColor, 0xFF000000);
      expect(model.renderRevision, 1);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
      expect(model.takeRenderRequest(), isFalse);
    });

    test('dispose detaches the registry listener and stops invalidations', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      int reads = 0;
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () {
          reads++;
          return _config(minimapEnabled: true);
        },
      );

      model.dispose();
      expect(model.isDisposed, isTrue);
      expect(registry.hasChangeListeners, isFalse);

      registry.setColorMap(<String?>[null, '#112233', '#000000']);
      expect(reads, 1);
      expect(model.settings!.backgroundColor, 0xFFFFFFFF);
      expect(model.renderRevision, 0);
      expect(model.renderState, OverviewRulerRenderState.notNeeded);
      expect(model.onFlushed(), isFalse);
      expect(model.onThemeChanged(), isFalse);
      expect(model.onConfigurationChanged(), isFalse);
      expect(model.takeRenderRequest(), isFalse);

      // Idempotent.
      model.dispose();
      expect(model.isDisposed, isTrue);
    });

    test('dispose leaves other registry listeners attached', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () => _config(minimapEnabled: true),
      );
      int other = 0;
      registry.addChangeListener((_) => other++);

      model.dispose();

      expect(registry.hasChangeListeners, isTrue);
      registry.setColorMap(<String?>[null, '#112233', '#000000']);
      expect(other, 1);
    });

    test('tracker and ruler both consume one setColorMap event in listener '
        'order; changedLanguages reaches neither', () {
      final LanguageTokenizationRegistry registry = _registryWith(<String?>[
        null,
        '#112233',
        '#FFFFFF',
      ]);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      addTearDown(tracker.dispose);
      int reads = 0;
      final DecorationsOverviewRulerModel model = DecorationsOverviewRulerModel(
        registry: registry,
        readConfiguration: () {
          reads++;
          return _config(minimapEnabled: true);
        },
      );
      addTearDown(model.dispose);
      final List<String> seen = <String>[];
      // Listener registered after both consumers sees their new state for the
      // same event: one setColorMap rebuilds the tracker table and re-renders
      // the ruler.
      registry.addChangeListener((TokenizationSupportChangedEvent event) {
        if (event.changedColorMap) {
          seen.add(
            '${_hex(tracker.getColor(ColorId.defaultBackground))}/'
            '${model.settings!.backgroundColor!.toRadixString(16)}',
          );
        }
      });
      int trackerNotifications = 0;
      tracker.addListener(() => trackerNotifications++);

      expect(reads, 1); // constructor only
      registry.setColorMap(<String?>[null, '#112233', '#000000']);

      expect(reads, 2);
      expect(trackerNotifications, 1);
      expect(seen, <String>['0,0,0,255/ff000000']);
      expect(model.renderRevision, 1);
      expect(tracker.getColor(ColorId.defaultBackground), Rgba8(0, 0, 0, 255));

      // `register` is a changedLanguages-only event: no table rebuild, no
      // ruler recompute/render, no tracker notification.
      registry.register('json', const _TagTokenizer());
      expect(reads, 2);
      expect(trackerNotifications, 1);
      expect(model.renderRevision, 1);
      expect(tracker.getColor(ColorId.defaultBackground), Rgba8(0, 0, 0, 255));

      // A second colour map: both consumers respond again.
      registry.setColorMap(<String?>[null, '#112233', '#FFFFFF']);
      expect(reads, 3);
      expect(trackerNotifications, 2);
      expect(model.renderRevision, 2);
      expect(seen.last, '255,255,255,255/ffffffff');
    });
  });
}

String _hex(Rgba8 color) => '${color.r},${color.g},${color.b},${color.a}';
