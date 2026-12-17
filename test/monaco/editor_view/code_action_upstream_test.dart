// Upstream-derived widget tests for code actions (MON-F-05).
//
// Reference: `contrib/codeAction/browser/codeAction.ts`, `codeActionController.ts`,
// `codeActionMenu.ts`, `codeActionCommands.ts`:
//  * Ctrl+. (Quick Fix) requests the selection range, excludes `source`
//    actions and applies the chosen edit + command (with arguments);
//  * the menu orders by the fixed group order and, inside a group, diagnostics
//    first then preferred actions, keeping provider order on ties;
//  * disabled actions are listed but cannot be run, and keyboard navigation
//    skips them (Enter on a fresh menu runs the first enabled action);
//  * the context menu "Source Action..." entry requests `source` actions and
//    shows only those;
//  * the Ctrl+. action requires a writable editor (`writable &&
//    hasCodeActionsProvider`);
//  * provider failures are isolated; a superseded request cannot overwrite the
//    newer picker; Escape closes and an empty result shows the empty state.
import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _pickerKey = ValueKey<String>(
  'monaco-code-action-picker',
);
const ValueKey<String> _emptyKey = ValueKey<String>('monaco-code-action-empty');

class _ActionProvider implements CodeActionProvider {
  _ActionProvider(this.actions);

  List<CodeAction> actions;
  int calls = 0;
  Range? lastRange;

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    lastRange = range;
    return actions;
  }
}

class _FailingProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => throw StateError('provider failed');
}

class _CompleterProvider implements CodeActionProvider {
  _CompleterProvider(this.completers, this.actionsPerCall);

  final List<Completer<List<CodeAction>?>> completers;
  final List<List<CodeAction>> actionsPerCall;

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) {
    final int index = completers.length;
    final Completer<List<CodeAction>?> completer =
        Completer<List<CodeAction>?>();
    completers.add(completer);
    if (index < actionsPerCall.length) {
      return completer.future.then(
        (List<CodeAction>? actions) => actions ?? actionsPerCall[index],
      );
    }
    return completer.future;
  }
}

Future<({MonacoEditorController controller, FocusNode focus})> _pump(
  WidgetTester tester, {
  String text = 'foo\nbar',
  CodeActionService? service,
  bool readOnly = false,
  void Function(MonacoEditorController controller)? configure,
  double height = 240,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(readOnly: readOnly),
  );
  configure?.call(controller);
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        codeActionService: service,
      ),
      height: height,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

Future<void> _ctrlPeriod(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.controlLeft,
  ], command: LogicalKeyboardKey.period);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

Future<void> _openContextMenu(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.shiftLeft,
  ], command: LogicalKeyboardKey.f10);
  await tester.pump();
}

List<String> _visibleLabels(WidgetTester tester) {
  final List<String> labels = <String>[];
  for (final Element element
      in find
          .descendant(of: find.byKey(_pickerKey), matching: find.byType(Text))
          .evaluate()) {
    final String? data = (element.widget as Text).data;
    // The preferred marker is a separate Text inside the row; skip it so the
    // list reflects headers + action titles.
    if (data != null && data != '★') labels.add(data);
  }
  return labels;
}

CodeAction _editAction(
  String title, {
  String kind = 'quickfix',
  bool preferred = false,
  bool withDiagnostic = false,
  String? disabled,
  List<Object?> commandArguments = const <Object?>[],
  String? command,
  List<MonacoTextEdit>? edit,
}) => CodeAction(
  title: title,
  kind: kind,
  isPreferred: preferred,
  disabled: disabled,
  command: command,
  commandArguments: commandArguments,
  diagnostics: withDiagnostic ? <Object>[const Object()] : const <Object>[],
  edit:
      edit ??
      <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: title),
      ],
);

void main() {
  testWidgets(
    'Ctrl+. forwards the selection range and applies edit + command arguments',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      final _ActionProvider provider = _ActionProvider(<CodeAction>[
        _editAction(
          'first-title',
          command: 'custom.cmd',
          commandArguments: <Object?>['arg', 2],
        ),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      final List<Object?> received = <Object?>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(
            tester,
            service: service,
            configure: (MonacoEditorController controller) {
              controller.registerCommand('custom.cmd', (Object? argument) {
                received.add(argument);
              });
            },
          );
      env.controller.setSelections(<Selection>[Selection(1, 1, 2, 4)]);
      await tester.pump();
      await _ctrlPeriod(tester);

      expect(provider.lastRange, Range(1, 1, 2, 4));
      expect(find.byKey(_pickerKey), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(env.controller.value, 'first-title\nbar');
      expect(received, hasLength(1));
      expect(received.single, <Object?>['arg', 2]);
      expect(find.byKey(_pickerKey), findsNothing);
    },
  );

  testWidgets(
    'menu order: diagnostics first, then preferred, preserving provider order',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          _editAction('plain'),
          _editAction('preferred', preferred: true),
          _editAction('diag', withDiagnostic: true),
          _editAction('diag-preferred', withDiagnostic: true, preferred: true),
        ]),
      );
      await _pump(tester, service: service);
      await _ctrlPeriod(tester);
      // Group header "quickfix" followed by the sorted actions.
      expect(_visibleLabels(tester), <String>[
        'quickfix',
        'diag-preferred',
        'diag',
        'preferred',
        'plain',
      ]);
      // The star marks preferred actions only (diagnostics are not shown as a
      // star).
      expect(find.text('★'), findsNWidgets(2));
    },
  );

  testWidgets(
    'disabled actions are listed, skipped by navigation and cannot be run',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          _editAction(
            'disabled preferred',
            preferred: true,
            disabled: '不可用',
            edit: const <MonacoTextEdit>[],
            command: 'custom.disabled',
          ),
          _editAction(
            'enabled preferred',
            preferred: true,
            edit: const <MonacoTextEdit>[],
            command: 'custom.enabled',
          ),
          _editAction(
            'plain',
            edit: const <MonacoTextEdit>[],
            command: 'custom.plain',
          ),
        ]),
      );
      final List<String> commandsRan = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(
            tester,
            service: service,
            configure: (MonacoEditorController controller) {
              for (final String id in <String>[
                'custom.disabled',
                'custom.enabled',
                'custom.plain',
              ]) {
                controller.registerCommand(id, (Object? _) {
                  commandsRan.add(id);
                });
              }
            },
          );
      await _ctrlPeriod(tester);
      expect(find.text('disabled preferred'), findsOneWidget);
      expect(find.text('不可用'), findsOneWidget);
      // Preferences sort first; the disabled preferred action stays listed
      // before the enabled preferred one (stable provider order).
      expect(_visibleLabels(tester), <String>[
        'quickfix',
        'disabled preferred',
        '不可用',
        'enabled preferred',
        'plain',
      ]);
      // Initial selection skips the disabled preferred action and lands on
      // the enabled preferred one.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(commandsRan, <String>['custom.enabled']);
      expect(env.controller.value, 'foo\nbar');

      // Reopen: tapping the disabled item keeps the picker open and does not
      // run the command.
      await _ctrlPeriod(tester);
      await tester.tap(find.text('disabled preferred'));
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(commandsRan, <String>['custom.enabled']);
      // ArrowDown from the initially selected "enabled preferred" reaches
      // "plain"; disabled entries are never selectable.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(commandsRan, <String>['custom.enabled', 'custom.plain']);
      expect(env.controller.value, 'foo\nbar');
    },
  );

  testWidgets(
    'Ctrl+. excludes source actions; the context menu Source Action entry requests only source actions',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          _editAction('quickfix action', kind: 'quickfix'),
          _editAction('source action', kind: 'source.organizeImports'),
        ]),
      );
      await _pump(tester, service: service, height: 420);

      await _ctrlPeriod(tester);
      expect(find.text('quickfix action'), findsOneWidget);
      expect(find.text('source action'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      await _openContextMenu(tester);
      await tester.tap(find.text('源代码操作…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(find.text('source action'), findsOneWidget);
      expect(find.text('quickfix action'), findsNothing);
    },
  );

  testWidgets(
    'read-only editors ignore Ctrl+. and hide the Source Action entry',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          _editAction('quickfix action'),
          _editAction('source action', kind: 'source.organizeImports'),
        ]),
      );
      await _pump(tester, service: service, readOnly: true, height: 420);
      await _ctrlPeriod(tester);
      expect(find.byKey(_pickerKey), findsNothing);
      await _openContextMenu(tester);
      expect(find.text('源代码操作…'), findsNothing);
      expect(find.text('全选'), findsOneWidget);
    },
  );

  testWidgets(
    'provider failures are isolated and empty results show the empty state',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _FailingProvider(),
      );
      final _ActionProvider winner = _ActionProvider(<CodeAction>[
        _editAction('ok'),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: winner,
      );
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, service: service);
      await _ctrlPeriod(tester);
      expect(find.text('ok'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(env.controller.value, 'foo\nbar');

      // Empty provider -> empty state; Enter does nothing.
      winner.actions = const <CodeAction>[];
      await _ctrlPeriod(tester);
      expect(find.byKey(_emptyKey), findsOneWidget);
      expect(find.text('No code actions available'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
    },
  );

  testWidgets('a superseded request cannot overwrite the newer picker', (
    WidgetTester tester,
  ) async {
    final CodeActionService service = CodeActionService();
    final List<Completer<List<CodeAction>?>> completers =
        <Completer<List<CodeAction>?>>[];
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _CompleterProvider(completers, const <List<CodeAction>>[]),
    );
    final ({MonacoEditorController controller, FocusNode focus}) env =
        await _pump(tester, service: service);
    await _ctrlPeriod(tester);
    expect(completers, hasLength(1));
    // Trigger a second request before the first resolves.
    await _ctrlPeriod(tester);
    expect(completers, hasLength(2));
    completers[1].complete(<CodeAction>[_editAction('second')]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('second'), findsOneWidget);
    // The stale first result must not replace the newer picker.
    completers[0].complete(<CodeAction>[_editAction('first')]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('second'), findsOneWidget);
    expect(find.text('first'), findsNothing);
    expect(env.controller.value, 'foo\nbar');
  });

  testWidgets('Escape closes the picker without applying anything', (
    WidgetTester tester,
  ) async {
    final CodeActionService service = CodeActionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ActionProvider(<CodeAction>[
        _editAction('action', command: 'custom.cmd'),
      ]),
    );
    bool ran = false;
    final ({MonacoEditorController controller, FocusNode focus}) env =
        await _pump(
          tester,
          service: service,
          configure: (MonacoEditorController controller) {
            controller.registerCommand('custom.cmd', (Object? _) {
              ran = true;
            });
          },
        );
    await _ctrlPeriod(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_pickerKey), findsNothing);
    expect(ran, isFalse);
    expect(env.controller.value, 'foo\nbar');
  });

  testWidgets(
    'lightbulb appears for valid code actions after the auto-trigger debounce and opens quick fix',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          CodeAction(
            title: 'Fix it',
            kind: 'quickfix',
            edit: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'baz'),
            ],
          ),
        ]),
      );
      await _pump(tester, text: 'foo\nbar', service: service);
      // `CodeActionOracle` debounces auto triggers by 250 ms.
      expect(find.byKey(const ValueKey<String>('monaco-lightbulb')), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('monaco-lightbulb')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('monaco-lightbulb')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(find.text('Fix it'), findsOneWidget);
    },
  );

  testWidgets(
    'lightbulb hides for disabled/empty/error actions and honors lightbulb.enabled',
    (WidgetTester tester) async {
      // Disabled actions -> no valid action -> no bulb.
      final CodeActionService disabled = CodeActionService();
      disabled.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          const CodeAction(title: 'Nope', disabled: 'not applicable'),
        ]),
      );
      await _pump(tester, text: 'foo', service: disabled);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('monaco-lightbulb')), findsNothing);

      final CodeActionService error = CodeActionService();
      error.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _FailingProvider(),
      );
      await _pump(tester, text: 'foo', service: error);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('monaco-lightbulb')), findsNothing);

      // `off` disables the bulb even with a valid action.
      final CodeActionService valid = CodeActionService();
      valid.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          const CodeAction(title: 'Fix it', kind: 'quickfix'),
        ]),
      );
      final MonacoEditorController off = MonacoEditorController(
        text: 'foo',
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{
            'lightbulb': <String, Object?>{'enabled': 'off'},
          },
        ),
      );
      addTearDown(off.dispose);
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        featureHost(
          SemiCodeEditor(
            controller: off,
            focusNode: focus,
            codeActionService: valid,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('monaco-lightbulb')), findsNothing);

      // `onCode`: a caret enclosed by whitespace on a non-empty line is
      // skipped (upstream `_getRangeOfSelectionUnlessWhitespaceEnclosed`).
      final MonacoEditorController onCode = MonacoEditorController(
        text: 'a  b',
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{
            'lightbulb': <String, Object?>{'enabled': 'onCode'},
          },
        ),
      );
      addTearDown(onCode.dispose);
      onCode.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      final FocusNode focus2 = FocusNode();
      addTearDown(focus2.dispose);
      await tester.pumpWidget(
        featureHost(
          SemiCodeEditor(
            controller: onCode,
            focusNode: focus2,
            codeActionService: valid,
          ),
        ),
      );
      await tester.pump();
      focus2.requestFocus();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('monaco-lightbulb')), findsNothing);

      // `on` ignores the on-code heuristic and shows the bulb there.
      onCode.options = onCode.options.copyWith(
        extraOptions: const <String, Object?>{
          'lightbulb': <String, Object?>{'enabled': 'on'},
        },
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('monaco-lightbulb')), findsOneWidget);
    },
  );

  testWidgets(
    'hovering a code action previews its text edits without applying them',
    (WidgetTester tester) async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          CodeAction(
            title: 'Replace foo',
            kind: 'quickfix',
            edit: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'baz'),
            ],
          ),
        ]),
      );
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, text: 'foo\nbar', service: service);
      await _ctrlPeriod(tester);
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('monaco-code-action-preview')),
        findsNothing,
      );

      final TestGesture gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.text('Replace foo')));
      await tester.pump();
      final Finder preview = find.byKey(
        const ValueKey<String>('monaco-code-action-preview'),
      );
      expect(preview, findsOneWidget);
      expect(
        find.descendant(of: preview, matching: find.textContaining('1:1-1:4')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: preview, matching: find.textContaining('"baz"')),
        findsOneWidget,
      );
      // Previewing never edits the document.
      expect(env.controller.value, 'foo\nbar');

      // Moving off the row clears the preview.
      await gesture.moveTo(const Offset(1, 1));
      await tester.pump();
      expect(preview, findsNothing);
    },
  );

  testWidgets(
    'quickFix/refactor/organizeImports have keybinding metadata and run from the palette',
    (WidgetTester tester) async {
      final KeybindingResolver linux = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      final KeybindingResolver mac = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'textInputFocus': true,
        'writable': true,
        'editorHasCodeActionsProvider': true,
      });
      expect(
        linux.resolve(const EditorKeyChord(EditorKey.period, ctrl: true), context),
        'editor.action.quickFix',
      );
      expect(
        mac.resolve(
          const EditorKeyChord(EditorKey.period, meta: true),
          context,
        ),
        'editor.action.quickFix',
      );
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.keyR, ctrl: true, shift: true),
          context,
        ),
        'editor.action.refactor',
      );
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.keyO, shift: true, alt: true),
          context,
        ),
        'editor.action.organizeImports',
      );
      // `writable && hasCodeActionsProvider` gates the editor actions.
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.period, ctrl: true),
          ContextKeyService(<String, Object?>{
            'textInputFocus': true,
            'writable': false,
            'editorHasCodeActionsProvider': true,
          }),
        ),
        isNot('editor.action.quickFix'),
      );
      final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;
      expect(
        catalog.metadataFor('editor.action.refactor')!.when,
        '!editorReadonly && editorHasCodeActionsProvider',
      );
      expect(
        catalog.metadataFor('editor.action.organizeImports')!.when,
        '!editorReadonly && editorHasCodeActionsProvider',
      );
      for (final String id in <String>[
        'editor.action.quickFix',
        'editor.action.refactor',
        'editor.action.sourceAction',
        'editor.action.organizeImports',
      ]) {
        expect(MonacoQuickAccessCommands.uiActionIds, contains(id));
        expect(catalog.metadataFor(id), isNotNull);
      }

      // `editor.action.refactor` from the command palette requests refactor actions.
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ActionProvider(<CodeAction>[
          CodeAction(
            title: 'Extract method',
            kind: 'refactor.extract',
            edit: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'baz'),
            ],
          ),
          const CodeAction(title: 'Quick fix', kind: 'quickfix'),
        ]),
      );
      await _pump(tester, text: 'foo', service: service);
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pump();
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-quick-command-input')),
        '重构',
      );
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey<String>('monaco-quick-command-item-editor.action.refactor'),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(find.text('Extract method'), findsOneWidget);
      expect(find.text('Quick fix'), findsNothing);
    },
  );
}
