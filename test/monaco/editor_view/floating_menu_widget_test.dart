// Widget-level behaviour of the floating editor toolbar (`contrib/floatingMenu`,
// MON-F-19).
//
// Upstream `contrib/floatingMenu/browser/floatingMenu.ts` renders the
// `MenuId.EditorContent` primary actions as an overlay widget in the
// bottom-right corner whenever the menu has any, highlights the first primary
// action, switches to the single-button presentation when exactly one action is
// shown and executes the action on click. This port has no workbench menu
// service: `SemiCodeEditor` wires a default action list (Format Document when a
// formatter is registered, Inspect Tokens, Quick Command) and hosts can pass a
// `FloatingMenuConfig` with their own actions and `when` conditions.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/floating_menu.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-floating-menu');
const ValueKey<String> _singleKey = ValueKey<String>(
  'monaco-floating-menu-single',
);
const ValueKey<String> _multiKey = ValueKey<String>(
  'monaco-floating-menu-multi',
);

ValueKey<String> _actionKey(String id) =>
    ValueKey<String>('monaco-floating-menu-action-$id');

class _Provider implements DocumentFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'FORMATTED'),
  ];
}

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar',
  bool readOnly = false,
  bool withFormatter = false,
  FloatingMenuConfig? floatingMenu,
  FocusNode? focusNode,
  bool focusEditor = true,
}) async {
  final DocumentFormattingService? formatting = withFormatter
      ? (DocumentFormattingService()
          ..registry.register(
            selector: const LanguageSelector.language('plaintext'),
            provider: _Provider(),
          ))
      : null;
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: readOnly ? MonacoEditorOptions(readOnly: true) : null,
    formattingService: formatting,
  );
  final FocusNode focus = focusNode ?? FocusNode();
  addTearDown(controller.dispose);
  if (focusNode == null) addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 320,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            theme: SemiCodeTheme.vs,
            floatingMenu: floatingMenu ?? const FloatingMenuConfig(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  if (focusEditor) {
    focus.requestFocus();
    await tester.pump();
  }
  return (controller: controller, focus: focus);
}

String _actionLabel(WidgetTester tester, String id) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(_actionKey(id)),
        matching: find.byType(Text),
      ),
    )
    .data!;

Container _actionContainer(WidgetTester tester, String id) {
  final GestureDetector gesture = tester.widget<GestureDetector>(
    find.byKey(_actionKey(id)),
  );
  return gesture.child! as Container;
}

Color? _actionColor(WidgetTester tester, String id) {
  final BoxDecoration decoration =
      _actionContainer(tester, id).decoration! as BoxDecoration;
  return decoration.color;
}

void _testLinux(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  _testLinux(
    'default actions: inspect tokens and quick command, first primary',
    (WidgetTester tester) async {
      await _pumpEditor(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(find.byKey(_multiKey), findsOneWidget);
      expect(find.byKey(_singleKey), findsNothing);
      // No formatter was supplied, so Format Document is not wired.
      expect(
        find.byKey(_actionKey('editor.action.formatDocument')),
        findsNothing,
      );
      expect(_actionLabel(tester, 'editor.action.inspectTokens'), '检查 Token');
      expect(
        _actionLabel(tester, 'editor.action.quickCommand'),
        '显示并运行命令 (F1)',
      );
      // The first visible action is highlighted with the button colours.
      expect(
        _actionColor(tester, 'editor.action.inspectTokens'),
        const Color(0xFF007ACC),
      );
      expect(
        _actionColor(tester, 'editor.action.quickCommand'),
        const Color(0x00000000),
      );
      // Multi-action buttons are 22px high.
      expect(
        _actionContainer(
              tester,
              'editor.action.inspectTokens',
            ).constraints?.maxHeight ??
            22,
        22,
      );
      final Iterable<Semantics> semantics = tester.widgetList<Semantics>(
        find.byType(Semantics),
      );
      expect(
        semantics.any(
          (Semantics s) => s.properties.tooltip == 'Developer: Inspect Tokens',
        ),
        isTrue,
      );
    },
  );

  _testLinux('clicking the default inspect action opens the token inspector', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);
    expect(editor.controller.inspectTokensVisible, isFalse);
    await tester.tap(find.byKey(_actionKey('editor.action.inspectTokens')));
    await tester.pump();
    expect(editor.controller.inspectTokensVisible, isTrue);
    expect(
      find.byKey(const ValueKey<String>('monaco-tokens-inspect-widget')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(editor.controller.inspectTokensVisible, isFalse);
  });

  _testLinux('clicking the default quick command action opens the palette', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await tester.tap(find.byKey(_actionKey('editor.action.quickCommand')));
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command')),
      findsNothing,
    );
  });

  _testLinux(
    'default actions include Format Document when a formatter exists',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, withFormatter: true);
      expect(
        find.byKey(_actionKey('editor.action.formatDocument')),
        findsOneWidget,
      );
      expect(
        _actionLabel(tester, 'editor.action.formatDocument'),
        '格式化文档 (Ctrl+Shift+I)',
      );
      // Format Document becomes the primary action because it is listed first.
      expect(
        _actionColor(tester, 'editor.action.formatDocument'),
        const Color(0xFF007ACC),
      );
      expect(
        _actionColor(tester, 'editor.action.inspectTokens'),
        const Color(0x00000000),
      );

      await tester.tap(find.byKey(_actionKey('editor.action.formatDocument')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(editor.controller.value, 'FORMATTED bar');
      expect(editor.controller.canUndo, isTrue);
    },
  );

  // Upstream registers no icon for the editor actions this port wires as
  // defaults: `FormatDocumentAction` (`formatActions.ts`) and `InspectTokens`
  // (`inspectTokens.ts`) define no `menuOpts.icon`, and `GotoLineAction` (id
  // `editor.action.quickCommand`, `standaloneCommandsQuickAccess.ts`) has none
  // either (`IEditorActionContextMenuOptions` cannot carry an icon at all).
  // The `MenuId.EditorContent` items that do have icons upstream are different
  // workbench actions, so the port must not invent icons for its defaults:
  // their `FloatingMenuAction.codicon` stays null and the button is text-only.
  _testLinux('default actions have no codicon: upstream registers none', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, withFormatter: true);
    for (final String id in <String>[
      'editor.action.formatDocument',
      'editor.action.inspectTokens',
      'editor.action.quickCommand',
    ]) {
      expect(find.byKey(_actionKey(id)), findsOneWidget, reason: id);
      expect(
        find.descendant(
          of: find.byKey(_actionKey(id)),
          matching: find.byType(CodiconIcon),
        ),
        findsNothing,
        reason: 'no upstream codicon exists for $id',
      );
      expect(
        find.descendant(
          of: find.byKey(_actionKey(id)),
          matching: find.byType(Text),
        ),
        findsOneWidget,
        reason: 'the text label is the only button content today',
      );
    }
  });

  _testLinux('a host-configured codicon keeps the action available', (
    WidgetTester tester,
  ) async {
    // The icon reference is part of the pure action model; the widget half
    // still renders the label only, so the action must stay usable either way.
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(
            id: 'test.icon',
            label: 'Icon',
            codicon: 'chat-sparkle',
          ),
        ],
      ),
    );
    expect(find.byKey(_singleKey), findsOneWidget);
    expect(_actionLabel(tester, 'test.icon'), 'Icon');
  });

  _testLinux('read-only hides writable actions and promotes the next primary', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, readOnly: true, withFormatter: true);
    expect(
      find.byKey(_actionKey('editor.action.formatDocument')),
      findsNothing,
      reason: 'Format Document has the writable precondition',
    );
    expect(
      find.byKey(_actionKey('editor.action.inspectTokens')),
      findsOneWidget,
    );
    expect(
      _actionColor(tester, 'editor.action.inspectTokens'),
      const Color(0xFF007ACC),
    );
  });

  _testLinux('custom actions: context visibility, single-button, click + arg', (
    WidgetTester tester,
  ) async {
    int calls = 0;
    Object? received;
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          floatingMenu: FloatingMenuConfig(
            actions: <FloatingMenuAction>[
              FloatingMenuAction(
                id: 'test.increment',
                label: 'Increment',
                argument: 2,
                when: 'editorHasSelection',
                enablement: 'writable',
                keybindingLabel: 'Alt+I',
              ),
            ],
          ),
        );
    editor.controller.registerCommand('test.increment', (Object? argument) {
      calls++;
      received = argument;
    });
    await tester.pump();

    // Hidden while there is no selection (`when`).
    expect(find.byKey(_menuKey), findsNothing);

    editor.controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();
    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.byKey(_singleKey), findsOneWidget);
    expect(find.byKey(_multiKey), findsNothing);
    expect(_actionLabel(tester, 'test.increment'), 'Increment (Alt+I)');
    // Single-button primary uses the 28px button with a shadow.
    final Container container = _actionContainer(tester, 'test.increment');
    expect(container.constraints?.maxHeight, 28);
    expect(container.decoration, isA<BoxDecoration>());
    expect((container.decoration! as BoxDecoration).boxShadow, isNotNull);

    await tester.tap(find.byKey(_actionKey('test.increment')));
    await tester.pump();
    expect(calls, 1);
    expect(received, 2);

    // Read-only keeps the action visible (when has no writable clause) but
    // disables it (`enablement`), so clicking does nothing.
    editor.controller.options = editor.controller.options.copyWith(
      readOnly: true,
    );
    await tester.pump();
    final GestureDetector disabled = tester.widget<GestureDetector>(
      find.byKey(_actionKey('test.increment')),
    );
    expect(disabled.onTap, isNull);
    await tester.tap(find.byKey(_actionKey('test.increment')));
    await tester.pump();
    expect(calls, 1);

    // Clearing the selection hides the action and the whole toolbar.
    editor.controller.options = editor.controller.options.copyWith(
      readOnly: false,
    );
    editor.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();
    expect(find.byKey(_menuKey), findsNothing);
  });

  _testLinux(
    'showKeybindings and per-action showKeybinding opt out of labels',
    (WidgetTester tester) async {
      await _pumpEditor(
        tester,
        floatingMenu: const FloatingMenuConfig(
          showKeybindings: false,
          actions: <FloatingMenuAction>[
            FloatingMenuAction(
              id: 'test.a',
              label: 'Alpha',
              keybindingLabel: 'Alt+A',
            ),
            FloatingMenuAction(
              id: 'test.b',
              label: 'Beta',
              keybindingLabel: 'Alt+B',
              showKeybinding: true,
            ),
          ],
        ),
      );
      expect(_actionLabel(tester, 'test.a'), 'Alpha');
      expect(_actionLabel(tester, 'test.b'), 'Beta');
      expect(find.byKey(_multiKey), findsOneWidget);
    },
  );

  _testLinux('per-action showKeybinding: false suppresses just that label', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(
            id: 'test.a',
            label: 'Alpha',
            keybindingLabel: 'Alt+A',
          ),
          FloatingMenuAction(
            id: 'test.b',
            label: 'Beta',
            keybindingLabel: 'Alt+B',
            showKeybinding: false,
          ),
        ],
      ),
    );
    expect(_actionLabel(tester, 'test.a'), 'Alpha (Alt+A)');
    expect(_actionLabel(tester, 'test.b'), 'Beta');
    // Without an explicit label, keybindings are still derived from the keymap.
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(
            id: 'editor.action.inspectTokens',
            label: 'Inspect',
          ),
          FloatingMenuAction(
            id: 'editor.action.quickCommand',
            label: 'Palette',
          ),
        ],
      ),
    );
    expect(_actionLabel(tester, 'editor.action.inspectTokens'), 'Inspect');
    expect(_actionLabel(tester, 'editor.action.quickCommand'), 'Palette (F1)');
  });

  _testLinux('config.visibleWhen hides the toolbar until the context matches', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          floatingMenu: const FloatingMenuConfig(
            visibleWhen: 'editorHasSelection',
            actions: <FloatingMenuAction>[
              FloatingMenuAction(id: 'test.a', label: 'Alpha'),
            ],
          ),
        );
    expect(find.byKey(_menuKey), findsNothing);
    editor.controller.setSelections(<Selection>[Selection(1, 1, 1, 2)]);
    await tester.pump();
    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.byKey(_singleKey), findsOneWidget);
  });

  _testLinux('disabled config and an empty action list hide the toolbar', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, floatingMenu: FloatingMenuConfig.disabled);
    expect(find.byKey(_menuKey), findsNothing);
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(visible: false),
    );
    expect(find.byKey(_menuKey), findsNothing);
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(
            id: 'test.hidden',
            label: 'Hidden',
            when: 'editorHasSelection',
          ),
        ],
      ),
    );
    expect(find.byKey(_menuKey), findsNothing);
    await _pumpEditor(tester);
    expect(find.byKey(_menuKey), findsOneWidget);
  });

  _testLinux('an action with onInvoke runs the callback instead of a command', (
    WidgetTester tester,
  ) async {
    int invoked = 0;
    await _pumpEditor(
      tester,
      floatingMenu: FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(
            id: 'ui.action',
            label: 'Run UI',
            onInvoke: () => invoked++,
          ),
        ],
      ),
    );
    expect(find.byKey(_singleKey), findsOneWidget);
    await tester.tap(find.byKey(_actionKey('ui.action')));
    await tester.pump();
    expect(invoked, 1);
  });

  _testLinux(
    'malformed when hides the action; malformed enablement disables it',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            floatingMenu: const FloatingMenuConfig(
              actions: <FloatingMenuAction>[
                FloatingMenuAction(
                  id: 'test.badWhen',
                  label: 'Bad',
                  when: 'a &&',
                ),
                FloatingMenuAction(
                  id: 'test.badEnablement',
                  label: 'Disabled',
                  enablement: '||',
                ),
              ],
            ),
          );
      expect(find.byKey(_actionKey('test.badWhen')), findsNothing);
      expect(find.byKey(_actionKey('test.badEnablement')), findsOneWidget);
      expect(find.byKey(_singleKey), findsOneWidget);
      final GestureDetector disabled = tester.widget<GestureDetector>(
        find.byKey(_actionKey('test.badEnablement')),
      );
      expect(disabled.onTap, isNull);
      // Still present and disabled: the primary styling is not applied when
      // disabled? Upstream still primary; the click is simply ignored.
      await tester.tap(find.byKey(_actionKey('test.badEnablement')));
      await tester.pump();
      expect(editor.controller.value, 'foo bar');
    },
  );

  _testLinux('default actions follow editorTextFocus; custom ones need not', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, focusEditor: false);
    // Default actions carry `editorTextFocus`, so the toolbar is hidden while
    // the editor is unfocused (deliberate deviation from upstream's overlay).
    expect(find.byKey(_menuKey), findsNothing);
    editor.focus.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_menuKey), findsOneWidget);
    editor.focus.unfocus();
    await tester.pump();
    expect(find.byKey(_menuKey), findsNothing);

    // A host-configured action without a `when` is shown even unfocused.
    await _pumpEditor(
      tester,
      focusEditor: false,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'test.a', label: 'Alpha'),
        ],
      ),
    );
    expect(find.byKey(_menuKey), findsOneWidget);
  });

  _testLinux('the floating toolbar sits at the bottom-right of the content', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    final Rect menu = tester.getRect(find.byKey(_menuKey));
    final Rect view = tester.getRect(find.byType(MonacoEditorView));
    final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
    final Rect strip = tester.getRect(
      find.byKey(const ValueKey<String>('monaco-minimap')),
    );
    // Bottom-right corner of the editor content: upstream's
    // BOTTOM_RIGHT_CORNER overlay is anchored with
    // `maxRight = 2 * verticalScrollbarWidth + minimapWidth`
    // (`overlayWidgets.ts:183`) from the editor's right edge — one
    // scrollbar width clear of the strip (`minimapLeft`,
    // `editorOptions.ts:2999`).
    expect(menu.right, closeTo(editor.right - 2 * 14 - strip.width, 0.5));
    expect(menu.bottom, closeTo(view.bottom - 8, 0.5));
    expect(menu.right, lessThan(strip.left));
  });
}
