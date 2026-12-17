// Upstream-derived widget tests for parameter hints / signature help (MON-F-43).
//
// Reference: `contrib/parameterHints/browser/parameterHintsModel.ts`,
// `parameterHints.ts`, `parameterHintsWidget.ts`:
//  * trigger characters from provider metadata open the widget; while active,
//    retrigger characters and content changes re-query, other typed characters
//    outside active state do not;
//  * the provider receives `SignatureHelpContext` (trigger kind, trigger
//    character, isRetrigger, activeSignatureHelp);
//  * Ctrl+Shift+Space invokes explicitly (`Invoke`), even when trigger-on-type
//    is disabled and in read-only editors;
//  * Up/Down switch overloads (wrapping only when `parameterHints.cycle`),
//    and cancel at the bounds without cycle;
//  * the active parameter is highlighted in the signature label;
//  * empty/null results, errors and cancellation hide/never show the widget;
//  * the first provider returning a result wins, failures fall through.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _overlayKey = ValueKey<String>('monaco-signature-help');

SignatureHelp _twoSignatures({
  int activeSignature = 0,
  int activeParameter = 0,
}) => SignatureHelp(
  signatures: const <SignatureInformation>[
    SignatureInformation(
      label: 'foo(int a, String b)',
      documentation: 'First overload',
      parameters: <ParameterInformation>[
        ParameterInformation(label: 'int a'),
        ParameterInformation(label: 'String b'),
      ],
    ),
    SignatureInformation(
      label: 'foo(double c, int d)',
      documentation: 'Second overload',
      parameters: <ParameterInformation>[
        ParameterInformation(label: 'double c'),
        ParameterInformation(label: 'int d'),
      ],
    ),
  ],
  activeSignature: activeSignature,
  activeParameter: activeParameter,
);

class _RecordingProvider
    implements
        SignatureHelpProvider,
        SignatureHelpContextProvider,
        SignatureHelpTriggerProvider {
  _RecordingProvider({
    this.help,
    this.onProvide,
  });

  SignatureHelp? help;
  Future<void> Function(CancellationToken token)? onProvide;
  final List<SignatureHelpContext> contexts = <SignatureHelpContext>[];

  @override
  List<String> get signatureHelpTriggerCharacters => const <String>['('];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[','];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) => throw StateError('context provider expected');

  @override
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  ) async {
    contexts.add(context);
    if (onProvide != null) await onProvide!(token);
    return help;
  }
}

class _FailingProvider
    implements
        SignatureHelpProvider,
        SignatureHelpContextProvider,
        SignatureHelpTriggerProvider {
  @override
  List<String> get signatureHelpTriggerCharacters => const <String>['('];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => throw StateError('broken');

  @override
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  ) async => throw StateError('broken');
}

class _NullProvider
    implements
        SignatureHelpProvider,
        SignatureHelpContextProvider,
        SignatureHelpTriggerProvider {
  @override
  List<String> get signatureHelpTriggerCharacters => const <String>['('];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => null;

  @override
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  ) async => null;
}

Future<({MonacoEditorController controller, FocusNode focus})> _pump(
  WidgetTester tester, {
  String text = '',
  SignatureHelpService? service,
  bool readOnly = false,
  MonacoParameterHintsOptions parameterHints =
      const MonacoParameterHintsOptions(),
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      readOnly: readOnly,
      parameterHints: parameterHints,
    ),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      Column(
        children: <Widget>[
          Expanded(
            child: SemiCodeEditor(
              controller: controller,
              focusNode: focus,
              signatureHelpService: service,
            ),
          ),
        ],
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

Future<void> _waitSignature(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}

List<String> _boldSpans(WidgetTester tester) {
  final List<String> bold = <String>[];
  for (final Text text in tester.widgetList<Text>(
    find.descendant(of: find.byKey(_overlayKey), matching: find.byType(Text)),
  )) {
    final InlineSpan? span = text.textSpan;
    if (span == null) continue;
    span.visitChildren((InlineSpan child) {
      if (child is TextSpan &&
          child.text != null &&
          child.style?.fontWeight == FontWeight.bold) {
        bold.add(child.text!);
      }
      return true;
    });
  }
  return bold;
}

void main() {
  testWidgets(
    'trigger characters open the widget and pass SignatureHelpContext',
    (WidgetTester tester) async {
      final SignatureHelpService service = SignatureHelpService();
      final _RecordingProvider provider = _RecordingProvider(
        help: _twoSignatures(),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await _pump(tester, service: service);

      // Typing a non-trigger character does not query providers.
      typeText(tester, 'a', caret: 1);
      await tester.pump();
      await _waitSignature(tester);
      expect(provider.contexts, isEmpty);
      expect(find.byKey(_overlayKey), findsNothing);

      // '(' is a trigger character.
      typeText(tester, 'a(', caret: 2);
      await tester.pump();
      await _waitSignature(tester);
      expect(find.byKey(_overlayKey), findsOneWidget);
      expect(provider.contexts, hasLength(1));
      expect(
        provider.contexts[0].triggerKind,
        SignatureHelpTriggerKind.triggerCharacter,
      );
      expect(provider.contexts[0].triggerCharacter, '(');
      expect(provider.contexts[0].isRetrigger, isFalse);
      expect(provider.contexts[0].activeSignatureHelp, isNull);

      // ',' is a retrigger character while visible.
      typeText(tester, 'a(,', caret: 3);
      await tester.pump();
      await _waitSignature(tester);
      expect(provider.contexts, hasLength(2));
      expect(
        provider.contexts[1].triggerKind,
        SignatureHelpTriggerKind.triggerCharacter,
      );
      expect(provider.contexts[1].triggerCharacter, ',');
      expect(provider.contexts[1].isRetrigger, isTrue);
      expect(provider.contexts[1].activeSignatureHelp, isNotNull);

      // Any other character while visible re-queries with ContentChange.
      typeText(tester, 'a(,)', caret: 4);
      await tester.pump();
      await _waitSignature(tester);
      expect(provider.contexts, hasLength(3));
      expect(
        provider.contexts[2].triggerKind,
        SignatureHelpTriggerKind.contentChange,
      );
      expect(provider.contexts[2].triggerCharacter, isNull);
      expect(provider.contexts[2].isRetrigger, isTrue);
      expect(find.byKey(_overlayKey), findsOneWidget);
    },
  );

  testWidgets(
    'Ctrl+Shift+Space invokes explicitly even when trigger-on-type is off and read-only',
    (WidgetTester tester) async {
      final SignatureHelpService service = SignatureHelpService();
      final _RecordingProvider provider = _RecordingProvider(
        help: _twoSignatures(),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await _pump(
        tester,
        text: 'foo(',
        service: service,
        readOnly: true,
        parameterHints: const MonacoParameterHintsOptions(enabled: false),
      );
      // Typing is impossible in a read-only editor and trigger-on-type is off.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byKey(_overlayKey), findsOneWidget);
      expect(provider.contexts, hasLength(1));
      expect(
        provider.contexts.single.triggerKind,
        SignatureHelpTriggerKind.invoke,
      );
      expect(provider.contexts.single.triggerCharacter, isNull);
      expect(provider.contexts.single.isRetrigger, isFalse);
    },
  );

  testWidgets('active parameter is highlighted and Up/Down cycle overloads', (
    WidgetTester tester,
  ) async {
    final SignatureHelpService service = SignatureHelpService();
    final _RecordingProvider provider = _RecordingProvider(
      help: _twoSignatures(activeParameter: 1),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await _pump(tester, text: 'foo(a, ', service: service);
    await pressShortcut(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.shiftLeft,
    ], command: LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('1/2'), findsOneWidget);
    // The second parameter (`String b`) is the active one.
    expect(_boldSpans(tester), <String>['String b']);

    // Down moves to the second overload and clamps the active parameter.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.text('2/2'), findsOneWidget);
    // `activeParameter` (1) is kept across overloads, so the second parameter
    // of the second signature is bold.
    expect(_boldSpans(tester), <String>['int d']);

    // Down again wraps to the first overload when `cycle` is on (default).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('without cycle, moving past the boundary cancels the widget', (
    WidgetTester tester,
  ) async {
    final SignatureHelpService service = SignatureHelpService();
    final _RecordingProvider provider = _RecordingProvider(
      help: _twoSignatures(activeSignature: 1),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await _pump(
      tester,
      text: 'foo(a, ',
      service: service,
      parameterHints: const MonacoParameterHintsOptions(cycle: false),
    );
    await pressShortcut(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.shiftLeft,
    ], command: LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('2/2'), findsOneWidget);
    // Already on the last overload: Down cancels (upstream `next()`).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.byKey(_overlayKey), findsNothing);
  });

  testWidgets('null/empty/error results and provider fallback', (
    WidgetTester tester,
  ) async {
    final SignatureHelpService service = SignatureHelpService();
    // Highest priority providers fail or return null; they still contribute
    // their trigger characters.
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      priority: 10,
      provider: _FailingProvider(),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      priority: 5,
      provider: _NullProvider(),
    );
    final _RecordingProvider winner = _RecordingProvider(
      help: _twoSignatures(),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      priority: 0,
      provider: winner,
    );
    await _pump(tester, service: service);
    typeText(tester, '(', caret: 1);
    await tester.pump();
    await _waitSignature(tester);
    expect(find.byKey(_overlayKey), findsOneWidget);
    expect(winner.contexts, hasLength(1));
    expect(winner.contexts.single.triggerCharacter, '(');

    // Empty signatures hide the widget.
    winner.help = const SignatureHelp(signatures: <SignatureInformation>[]);
    typeText(tester, '(,', caret: 2);
    await tester.pump();
    await _waitSignature(tester);
    expect(find.byKey(_overlayKey), findsNothing);

    // A provider error must not throw into the widget.
    winner.help = _twoSignatures();
    winner.onProvide = (CancellationToken _) async =>
        throw StateError('provider exploded');
    typeText(tester, '(,(', caret: 3);
    await tester.pump();
    await _waitSignature(tester);
    expect(find.byKey(_overlayKey), findsNothing);
  });

  testWidgets('disabling parameterHints or blurring cancels pending requests', (
    WidgetTester tester,
  ) async {
    final SignatureHelpService service = SignatureHelpService();
    final Completer<void> release = Completer<void>();
    final _RecordingProvider provider = _RecordingProvider(
      help: _twoSignatures(),
      onProvide: (CancellationToken token) async {
        await release.future;
      },
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    final ({MonacoEditorController controller, FocusNode focus}) env =
        await _pump(tester, service: service);
    typeText(tester, '(', caret: 1);
    await tester.pump();
    await _waitSignature(tester);
    // The request is still pending: nothing is shown yet.
    expect(find.byKey(_overlayKey), findsNothing);

    // Turning `parameterHints.enabled` off cancels the in-flight request.
    env.controller.options = env.controller.options.copyWith(
      parameterHints: const MonacoParameterHintsOptions(enabled: false),
    );
    await tester.pump();
    release.complete();
    await tester.pump();
    await _waitSignature(tester);
    expect(find.byKey(_overlayKey), findsNothing);
  });

  testWidgets('a superseded in-flight request is dropped', (
    WidgetTester tester,
  ) async {
    final List<Completer<SignatureHelp?>> completers =
        <Completer<SignatureHelp?>>[];
    // First explicit request is pending; trigger again and complete both; the
    // stale first result must not be shown.
    final SignatureHelpService blocking = SignatureHelpService();
    blocking.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _BlockingProvider(completers),
    );
    await _pump(tester, text: 'foo(', service: blocking);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(completers, hasLength(1));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(completers, hasLength(2));
    completers[0].complete(_twoSignatures());
    await tester.pump();
    // Stale first result is dropped (request counter moved on).
    expect(find.byKey(_overlayKey), findsNothing);
    completers[1].complete(_twoSignatures(activeSignature: 1));
    await tester.pump();
    expect(find.byKey(_overlayKey), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
  });
  testWidgets(
    'SignatureInformation.activeParameter overrides the top-level value',
    (WidgetTester tester) async {
      final SignatureHelpService service = SignatureHelpService();
      final _RecordingProvider provider = _RecordingProvider(
        help: const SignatureHelp(
          signatures: <SignatureInformation>[
            SignatureInformation(
              label: 'foo(int a, String b)',
              parameters: <ParameterInformation>[
                ParameterInformation(label: 'int a'),
                ParameterInformation(label: 'String b'),
              ],
              activeParameter: 0,
            ),
            SignatureInformation(
              label: 'foo(double c, int d)',
              parameters: <ParameterInformation>[
                ParameterInformation(label: 'double c'),
                ParameterInformation(label: 'int d'),
              ],
              activeParameter: 1,
            ),
          ],
          activeSignature: 1,
          activeParameter: 0,
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await _pump(tester, text: 'foo(a, ', service: service);
      await pressShortcut(tester, <LogicalKeyboardKey>[
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
      ], command: LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 10));
      // Signature 1 declares activeParameter 1 -> `int d` is bold even though
      // the top-level `activeParameter` is 0.
      expect(_boldSpans(tester), <String>['int d']);
      // Moving to signature 0 uses that signature's own activeParameter (0).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(_boldSpans(tester), <String>['int a']);
    },
  );

  testWidgets(
    'the overlay is interactive: next/previous buttons cycle signatures',
    (WidgetTester tester) async {
      final SignatureHelpService service = SignatureHelpService();
      final _RecordingProvider provider = _RecordingProvider(
        help: _twoSignatures(),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await _pump(tester, text: 'foo(a, ', service: service);
      await pressShortcut(tester, <LogicalKeyboardKey>[
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
      ], command: LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('1/2'), findsOneWidget);

      // The overlay is no longer wrapped in an IgnorePointer: the buttons are
      // tappable and cycle through the overloads.
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-signature-help-next')),
      );
      await tester.pump();
      expect(find.text('2/2'), findsOneWidget);
      expect(_boldSpans(tester), <String>['double c']);

      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-signature-help-prev')),
      );
      await tester.pump();
      expect(find.text('1/2'), findsOneWidget);
      expect(_boldSpans(tester), <String>['int a']);
    },
  );

  testWidgets(
    'keyboard cursor movement retriggers; a mouse selection cancels',
    (WidgetTester tester) async {
      final SignatureHelpService service = SignatureHelpService();
      final _RecordingProvider provider = _RecordingProvider(
        help: _twoSignatures(),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, text: 'foo(a, ', service: service);
      // Put the caret at the end of the call so a keyboard move changes it.
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 8)),
      ]);
      await tester.pump();
      await pressShortcut(tester, <LogicalKeyboardKey>[
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
      ], command: LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byKey(_overlayKey), findsOneWidget);
      expect(provider.contexts, hasLength(1));
      expect(provider.contexts.single.triggerKind, SignatureHelpTriggerKind.invoke);

      // Keyboard cursor movement (`userInitiated` selection change): upstream
      // `onCursorChange` retriggers with ContentChange.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(provider.contexts, hasLength(2));
      expect(
        provider.contexts.last.triggerKind,
        SignatureHelpTriggerKind.contentChange,
      );
      expect(provider.contexts.last.isRetrigger, isTrue);
      expect(find.byKey(_overlayKey), findsOneWidget);

      // Clicking in the text changes the selection from the mouse:
      // `onCursorChange` cancels the widget instead of re-querying.
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await tester.tapAt(
        origin +
            Offset(
              view.metrics.charWidth * 0.5,
              view.metrics.lineHeight / 2,
            ),
      );
      await tester.pump();
      expect(find.byKey(_overlayKey), findsNothing);
      expect(env.controller.primarySelection.startColumn, lessThan(7));
      expect(provider.contexts, hasLength(2));
    },
  );

  testWidgets(
    'trigger/close/next/prev commands have keybinding metadata and context keys',
    (WidgetTester tester) async {
      // Upstream `ParameterHintsController` / `provideSignatureHelp.Context`:
      //   triggerParameterHints  CtrlCmd+Shift+Space (editorHasSignatureHelpProvider)
      //   closeParameterHints    Escape / Shift+Escape (parameterHintsVisible)
      //   showPrev/NextParameterHint Up/Down / Alt+Up/Down
      //                           (parameterHintsVisible &&
      //                            parameterHintsMultipleSignatures)
      final KeybindingResolver linux = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      final KeybindingResolver mac = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      ContextKeyService hints(bool visible, {bool multiple = false}) =>
          ContextKeyService(<String, Object?>{
            'editorTextFocus': true,
            'parameterHintsVisible': visible,
            'parameterHintsMultipleSignatures': multiple,
          });

      const EditorKeyChord ctrlShiftSpace = EditorKeyChord(
        EditorKey.space,
        ctrl: true,
        shift: true,
      );
      expect(
        linux.resolve(ctrlShiftSpace, hints(false)),
        'editor.action.triggerParameterHints',
      );
      expect(
        mac.resolve(
          const EditorKeyChord(EditorKey.space, meta: true, shift: true),
          hints(false),
        ),
        'editor.action.triggerParameterHints',
      );
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.escape),
          hints(true),
        ),
        'closeParameterHints',
      );
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.escape, shift: true),
          hints(true),
        ),
        'closeParameterHints',
      );
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.arrowDown),
          hints(true, multiple: true),
        ),
        'showNextParameterHint',
      );
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.arrowUp),
          hints(true, multiple: true),
        ),
        'showPrevParameterHint',
      );
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.arrowDown, alt: true),
          hints(true, multiple: true),
        ),
        'showNextParameterHint',
      );
      // Without multiple signatures the arrow rules do not fire; the core
      // cursor command wins.
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.arrowDown),
          hints(true),
        ),
        'cursorDown',
      );
      // Without visible hints Escape is not the parameter-hints command.
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.escape),
          hints(false),
        ),
        isNot('closeParameterHints'),
      );

      // Catalog metadata and quick-command labels.
      final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;
      expect(
        catalog.metadataFor('editor.action.triggerParameterHints')!.when,
        'editorHasSignatureHelpProvider',
      );
      expect(
        catalog.metadataFor('closeParameterHints')!.when,
        'parameterHintsVisible',
      );
      expect(
        catalog.metadataFor('showNextParameterHint')!.when,
        'parameterHintsVisible && parameterHintsMultipleSignatures',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.triggerParameterHints',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+Shift+Space',
      );
      for (final String id in <String>[
        'editor.action.triggerParameterHints',
        'closeParameterHints',
        'showPrevParameterHint',
        'showNextParameterHint',
      ]) {
        expect(MonacoQuickAccessCommands.uiActionIds, contains(id));
        expect(catalog.metadataFor(id), isNotNull);
      }

      // `availableCommands` hides the context-key-gated commands while the
      // hints are not visible and shows them while they are.
      List<String> ids({required bool visible, bool multiple = false}) {
        return MonacoCommandCatalog.availableCommands(
            catalog.descriptors,
            availableIds: MonacoQuickAccessCommands.uiActionIds.toSet(),
            context: ContextKeyService(<String, Object?>{
              'editorTextFocus': true,
              'editorHasSignatureHelpProvider': true,
              'parameterHintsVisible': visible,
              'parameterHintsMultipleSignatures': multiple,
            }),
          )
          .map((MonacoCommandMetadata d) => d.id)
          .toList();
      }
      expect(ids(visible: false), isNot(contains('closeParameterHints')));
      expect(ids(visible: true), contains('closeParameterHints'));
      expect(ids(visible: true), isNot(contains('showNextParameterHint')));
      expect(
        ids(visible: true, multiple: true),
        containsAll(<String>['showNextParameterHint', 'showPrevParameterHint']),
      );
    },
  );

}

/// Provider that hands out a fresh completer for every call so tests can
/// control resolution order.
class _BlockingProvider
    implements
        SignatureHelpProvider,
        SignatureHelpContextProvider,
        SignatureHelpTriggerProvider {
  _BlockingProvider(this.completers);

  final List<Completer<SignatureHelp?>> completers;

  @override
  List<String> get signatureHelpTriggerCharacters => const <String>['('];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) => throw StateError('context provider expected');

  @override
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  ) {
    final Completer<SignatureHelp?> completer = Completer<SignatureHelp?>();
    completers.add(completer);
    return completer.future;
  }
}
