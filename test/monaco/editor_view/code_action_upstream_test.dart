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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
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
}
