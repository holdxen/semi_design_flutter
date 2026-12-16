import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';
import '../overlay/dialog_engine/helper/navigator_observer.dart';
import 'semi_scroll_behavior.dart';
import '../theme/semi_theme.dart';
import '../theme/semi_theme_data.dart';

/// Selects the application theme without depending on Material.
enum SemiThemeMode { system, light, dark }

/// A widgets-only application shell with Semi themes and Navigator routing.
class SemiApp extends StatelessWidget {
  const SemiApp({
    super.key,
    this.theme,
    this.darkTheme,
    this.themeMode = SemiThemeMode.system,
    this.home,
    this.title = '',
    this.color,
    this.builder,
    this.routes = const <String, WidgetBuilder>{},
    this.onGenerateRoute,
    this.onUnknownRoute,
    this.initialRoute,
    this.navigatorKey,
    this.navigatorObservers = const <NavigatorObserver>[],
    this.pageRouteBuilder,
    this.locale,
    this.localizationsDelegates,
    this.supportedLocales = SemiLocalizations.supportedLocales,
    this.debugShowCheckedModeBanner = true,
    this.scrollBehavior = const SemiScrollBehavior(),
  });

  final SemiThemeData? theme;
  final SemiThemeData? darkTheme;
  final SemiThemeMode themeMode;
  final Widget? home;
  final String title;
  final Color? color;
  final TransitionBuilder? builder;
  final Map<String, WidgetBuilder> routes;
  final RouteFactory? onGenerateRoute;
  final RouteFactory? onUnknownRoute;
  final String? initialRoute;
  final GlobalKey<NavigatorState>? navigatorKey;
  final List<NavigatorObserver> navigatorObservers;

  /// Defaults to a widgets [PageRouteBuilder] with no transition.
  final PageRouteFactory? pageRouteBuilder;
  final Locale? locale;
  final Iterable<LocalizationsDelegate<dynamic>>? localizationsDelegates;
  final Iterable<Locale> supportedLocales;
  final bool debugShowCheckedModeBanner;

  /// Scroll behavior applied to every [Scrollable] below this app.
  ///
  /// Defaults to [SemiScrollBehavior], which paints a [SemiScrollBar] on all
  /// descendant scrollables, including plain `ListView`/`GridView`. Pass
  /// another [ScrollBehavior] to customize, or
  /// `const ScrollBehavior()` to restore Flutter's default.
  final ScrollBehavior scrollBehavior;

  /// Stable engine binder — one observer instance survives rebuilds.
  static final SmartNavigatorObserver _dialogEngineObserver =
      SmartNavigatorObserver();

  @override
  Widget build(BuildContext context) {
    // Validate the caller's configuration before installing our own builder.
    assert(home == null || !routes.containsKey(Navigator.defaultRouteName));
    assert(
      builder != null ||
          home != null ||
          routes.containsKey('/') ||
          onGenerateRoute != null ||
          onUnknownRoute != null,
    );
    assert(
      home != null ||
          routes.isNotEmpty ||
          onGenerateRoute != null ||
          onUnknownRoute != null ||
          (builder != null &&
              navigatorKey == null &&
              initialRoute == null &&
              navigatorObservers.isEmpty),
    );
    // Resolve the theme brightness *before* WidgetsApp so the task/system
    // color (`WidgetsApp.color`) follows the same theme the builder applies.
    // `MediaQuery` may not exist yet at this level, so fall back to the
    // platform dispatcher brightness (the builder below still reacts to any
    // inner MediaQuery override).
    final platformDark =
        (MediaQuery.maybePlatformBrightnessOf(context) ??
            WidgetsBinding.instance.platformDispatcher.platformBrightness) ==
        Brightness.dark;
    final dark = switch (themeMode) {
      SemiThemeMode.system => platformDark,
      SemiThemeMode.light => false,
      SemiThemeMode.dark => true,
    };
    final resolvedTheme = dark
        ? darkTheme ?? const SemiThemeData.dark()
        : theme ?? const SemiThemeData.light();
    // Builder-only apps have no Navigator (child == null) — WidgetsApp
    // rejects observers without one; the engine binds manually there.
    final hasNavigator =
        home != null ||
        routes.isNotEmpty ||
        onGenerateRoute != null ||
        onUnknownRoute != null;
    return WidgetsApp(
      navigatorKey: navigatorKey,
      // The dialog engine (vendored flutter_smart_dialog — SemiModal substrate)
      // binds itself to the navigator's ambient overlay through this observer,
      // so dialogs work with zero app-level init (PROVENANCE.md).
      navigatorObservers: [
        ...navigatorObservers,
        if (hasNavigator) _dialogEngineObserver,
      ],
      home: home,
      routes: routes,
      onGenerateRoute: onGenerateRoute,
      onUnknownRoute: onUnknownRoute,
      initialRoute: initialRoute,
      pageRouteBuilder: pageRouteBuilder ?? _pageRoute,
      title: title,
      color: color ?? resolvedTheme.colors.colorBg0,
      locale: locale,
      localizationsDelegates: <LocalizationsDelegate<dynamic>>[
        SemiLocalizations.delegate,
        ...?localizationsDelegates,
      ],
      supportedLocales: supportedLocales,
      debugShowCheckedModeBanner: debugShowCheckedModeBanner,
      builder: (context, child) {
        final dark = switch (themeMode) {
          SemiThemeMode.system =>
            MediaQuery.platformBrightnessOf(context) == Brightness.dark,
          SemiThemeMode.light => false,
          SemiThemeMode.dark => true,
        };
        final data = dark
            ? darkTheme ?? const SemiThemeData.dark()
            : theme ?? const SemiThemeData.light();
        final typography = data.typography;
        return ScrollConfiguration(
          behavior: scrollBehavior,
          child: SemiTheme(
            data: data,
            child: DefaultTextStyle(
              style: TextStyle(
                fontFamily: typography.fontFamily,
                fontFamilyFallback: typography.fontFamilyFallback,
                fontSize: typography.fontSizeRegular,
                fontWeight: typography.fontWeightRegular,
                // ★ NO `height` anywhere in this library: Flutter's
                // `TextStyle.height` is not CSS line-height — it scales
                // ascent/descent and drops the baseline (~2px low) while
                // inflating the line box (the recurring "文字偏下/裁剪"
                // family; docs/semi_input.md). Text lays out at natural
                // metrics; line boxes are owned by layout widgets
                // (SizedBox/Align/Padding with the lineHeight* tokens).
                color: data.colors.colorText0,
              ),
              child: ColoredBox(
                color: data.colors.colorBg0,
                child: Builder(
                  builder: (context) => builder != null
                      ? builder!(context, child)
                      : child ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static PageRoute<T> _pageRoute<T>(
    RouteSettings settings,
    WidgetBuilder builder,
  ) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    );
  }
}
