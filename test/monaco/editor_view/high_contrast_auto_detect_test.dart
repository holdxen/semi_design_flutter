// Widget-level high-contrast behaviour: platform auto-detection and the
// `editor.action.toggleHighContrast` command/host-keybinding path.
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `standalone/browser/standaloneThemeService.ts` — `_autoDetectHighContrast`
//     defaults to true and `_onOSSchemeChanged()` follows the host's
//     `(forced-colors: active)` signal, keeping the dark/light base
//     (`vs` <-> `hc-light`, `vs-dark` <-> `hc-black`).
//   * `standalone/browser/toggleHighContrast/toggleHighContrast.ts` —
//     `editor.action.toggleHighContrast` (no precondition, no default
//     keybinding upstream; a host may bind it through `extraKeybindings`).
//
// Flutter has no forced-colors media query; `SemiCodeEditor` reads
// `PlatformDispatcher.accessibilityFeatures.highContrast` (observed through
// `WidgetsBindingObserver.didChangeAccessibilityFeatures`) and an ancestor
// `MediaQuery.highContrast`, then feeds the state into `MonacoThemes`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String text = 'hello\nworld',
  MediaQueryData? mediaQuery,
  MonacoEditorController? controller,
  FocusNode? focusNode,
  List<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
}) async {
  final MonacoEditorController c =
      controller ?? MonacoEditorController(text: text);
  final FocusNode focus = focusNode ?? FocusNode();
  addTearDown(() {
    if (controller == null) c.dispose();
    if (focusNode == null) focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: mediaQuery ?? const MediaQueryData(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(
              controller: c,
              focusNode: focus,
              extraKeybindings: extraKeybindings,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return c;
}

/// Rebuilds the tree above the existing editor with a new MediaQuery.
Future<void> _setMediaQuery(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus,
  MediaQueryData data,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: data,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// A chord supplied by the host through `SemiCodeEditor.extraKeybindings`; the
/// default keymap intentionally has no binding for the toggle action.
const EditorKeyChord _hostToggleChord = EditorKeyChord(
  EditorKey.keyH,
  ctrl: true,
  shift: true,
  alt: true,
);

const List<KeybindingRule> _hostToggleBinding = <KeybindingRule>[
  KeybindingRule(_hostToggleChord, 'editor.action.toggleHighContrast'),
];

Future<void> _sendHostToggleChord(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

/// The base foreground painted by the editor viewport; it comes from
/// `MonacoThemes.currentTheme.semiTheme` unless the host supplied a theme.
Color? _editorForeground(WidgetTester tester) =>
    tester.widget<EditorViewport>(find.byType(EditorViewport)).textStyle.color;

void main() {
  setUp(MonacoThemes.resetForTesting);
  tearDown(MonacoThemes.resetForTesting);

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
  });

  group('platform high-contrast auto-detection', () {
    testWidgets('reads the platform flag at startup', (
      WidgetTester tester,
    ) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await _pumpEditor(tester);

      expect(MonacoThemes.highContrastActive, isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
    });

    testWidgets('follows didChangeAccessibilityFeatures on a light theme', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      expect(MonacoThemes.currentTheme.isHighContrast, isFalse);
      expect(
        _editorForeground(tester),
        MonacoThemes.vs.semiTheme.colors.foreground,
      );

      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await tester.pump();
      expect(MonacoThemes.highContrastActive, isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      expect(MonacoThemes.currentTheme.isHighContrast, isTrue);
      expect(
        _editorForeground(tester),
        MonacoThemes.hcLight.semiTheme.colors.foreground,
      );

      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: false);
      await tester.pump();
      expect(MonacoThemes.highContrastActive, isFalse);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      expect(
        _editorForeground(tester),
        MonacoThemes.vs.semiTheme.colors.foreground,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the dark base: vs-dark <-> hc-black', (
      WidgetTester tester,
    ) async {
      MonacoThemes.setTheme('vs-dark');
      await _pumpEditor(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await tester.pump();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));

      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: false);
      await tester.pump();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
    });

    testWidgets('an unrelated accessibility change does not flip the theme', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester);
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(boldText: true);
      await tester.pump();
      expect(MonacoThemes.highContrastActive, isFalse);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    testWidgets('respects setAutoDetectHighContrast(false)', (
      WidgetTester tester,
    ) async {
      MonacoThemes.setAutoDetectHighContrast(false);
      await _pumpEditor(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));

      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await tester.pump();
      // The host signal is remembered but does not switch the theme while
      // auto-detection is off (upstream `_onOSSchemeChanged`).
      expect(MonacoThemes.highContrastActive, isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));

      // Re-enabling auto-detection reconciles with the stored signal.
      MonacoThemes.setAutoDetectHighContrast(true);
      await tester.pump();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));

      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: false);
      await tester.pump();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    testWidgets('stops observing the platform after dispose', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));

      await tester.pumpWidget(const SizedBox.shrink());
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await tester.pump();
      expect(MonacoThemes.highContrastActive, isFalse);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });
  });

  group('MediaQuery high-contrast override', () {
    testWidgets('an ancestor MediaQuery.highContrast drives the theme', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'hello\nworld',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await _setMediaQuery(
        tester,
        controller,
        focus,
        const MediaQueryData(highContrast: true),
      );
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));

      await _setMediaQuery(
        tester,
        controller,
        focus,
        const MediaQueryData(highContrast: false),
      );
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    testWidgets('platform and MediaQuery signals are OR-ed', (
      WidgetTester tester,
    ) async {
      // Platform says high contrast while the ambient MediaQuery is the plain
      // default (many hosts/tests wrap the editor in a bare MediaQuery).
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await _pumpEditor(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
    });
  });

  group('toggle command through a host keybinding', () {
    testWidgets('host extraKeybindings can bind the toggle and it toggles the '
        'editor theme and back', (WidgetTester tester) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        extraKeybindings: _hostToggleBinding,
      );
      int notifications = 0;
      void listener() => notifications++;
      MonacoThemes.current.addListener(listener);
      addTearDown(() => MonacoThemes.current.removeListener(listener));

      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      await _sendHostToggleChord(tester);
      expect(notifications, greaterThanOrEqualTo(1));
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      expect(
        _editorForeground(tester),
        MonacoThemes.hcLight.semiTheme.colors.foreground,
      );
      expect(controller.value, 'hello\nworld');

      await _sendHostToggleChord(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      expect(
        _editorForeground(tester),
        MonacoThemes.vs.semiTheme.colors.foreground,
      );
    });

    testWidgets('toggles back to hc-black for a dark theme', (
      WidgetTester tester,
    ) async {
      MonacoThemes.setTheme('vs-dark');
      await _pumpEditor(tester, extraKeybindings: _hostToggleBinding);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

      await _sendHostToggleChord(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      await _sendHostToggleChord(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
    });

    testWidgets('works on a read-only editor', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      await _pumpEditor(
        tester,
        controller: controller,
        extraKeybindings: _hostToggleBinding,
      );

      await _sendHostToggleChord(tester);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
    });
  });
}
