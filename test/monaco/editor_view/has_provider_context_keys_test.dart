// The remaining language-id-only `has*Provider` context keys — the
// candidate-scored provider lookups behind them (audit entry MON-F-52).
//
// REQUIRES the wave179 `semi_code_editor.dart` hunks (saved as
// `/tmp/wave179-cb-semi.diff` and listed in `wave179_report.md`): every key
// below is computed with `<service>.registry.hasProvidersForCandidate(
// controller.languageFeatureCandidate)` in `_buildKeyContext` /
// `_contextMenuItems` and read back through the new generic
// `SemiCodeEditorStateOf.appliedContextKeysForTest` hook. The controller-owned
// `hasRenameProvider` / `hasDocumentFormattingProvider` come from
// `monaco_editor_controller.dart`, which is in the regular diff.
//
// Without the semi hunks this file does not compile (the hook is gone); with
// the hook present but the legacy language-id computation restored, the
// glob-scoped cases below fail — `hasProvidersFor` only compares the language
// id (`language_features.dart:1341-1342`) and therefore answers `true` for a
// registration whose `pattern` / `globPattern` / `scheme` constraint excludes
// this document, and `false` for a glob-only registration that *does* match
// (`LanguageSelector.matches` sees neither a language id nor a RegExp
// `pattern`). Upstream's `has(model)` scores every constraint instead.
//
// Upstream (VS Code `bfbf12b35b9`), `src/vs/editor/browser/widget/codeEditor/
// codeEditorWidget.ts:2399-2425` — `_update()` sets every key from the
// candidate registry inside `_contextKeyService.bufferChangeEvents(...)`:
//   :2409 `codeLensProvider.has(model)`          → `hasCodeLensProvider`
//   :2410 `definitionProvider.has(model)`        → `hasDefinitionProvider`
//   :2411 `declarationProvider.has(model)`       → `hasDeclarationProvider`
//   :2416 `documentSymbolProvider.has(model)`    → `hasDocumentSymbolProvider`
//   :2417 `referenceProvider.has(model)`         → `hasReferenceProvider`
//   :2418 `renameProvider.has(model)`            → `hasRenameProvider`
//   :2419 `signatureHelpProvider.has(model)`     → `hasSignatureHelpProvider`
//   :2421 `documentFormattingEditProvider.has(model) ||
//          documentRangeFormattingEditProvider.has(model)`
//                                               → `hasDocumentFormattingProvider`
// `has(model)` is `all(model).length > 0`
// (`src/vs/editor/common/languageFeatureRegistry.ts:92-94`) and `all` runs
// `_updateScores(model, false)` (`:171-189`) building
// `new MatchCandidate(model.uri, model.getLanguageId(), …)`, so every
// selector constraint is scored against the document.
//
// `:2346-2355` registers `const update = () => this._update()` on
// `_editor.onDidChangeModel`, `_editor.onDidChangeModelLanguage` and each
// registry's `onDidChange`. The port has no long-lived `_update` subscription
// for these keys: `_keyContext()` -> `_buildKeyContext` rebuilds the whole
// map per evaluation and nothing is cached, so a model change, a language
// change and a provider-registry change are all observed on the next read —
// the same three triggers. The re-evaluation tests below pin that.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'upstream_feature_support.dart';

/// The host-supplied URI the candidate scores `pattern` / `globPattern`
/// filters against (`MonacoEditorController.documentUri`, the port's
/// `model.uri`).
const String _documentUri = 'file:///work/lib/main.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');

/// Both published spellings of every key wave179 converted off the legacy
/// language-id-only walk, plus the two controller-owned rename spellings.
const List<String> _convertedKeys = <String>[
  'editorHasCodeLensProvider',
  'hasCodeLensProvider',
  'editorHasSignatureHelpProvider',
  'hasSignatureHelpProvider',
  'editorHasDocumentSymbolProvider',
  'hasDocumentSymbolProvider',
  'editorHasDefinitionProvider',
  'hasDefinitionProvider',
  'editorHasDeclarationProvider',
  'hasDeclarationProvider',
  'editorHasReferenceProvider',
  'hasReferenceProvider',
  'editorHasRenameProvider',
  'hasRenameProvider',
];

// ---------------------------------------------------------------------------
// Providers. The keys only read the registries, so no provider is ever asked
// for an answer; every stub returns `null`.
// ---------------------------------------------------------------------------

class _CodeLensProvider implements CodeLensProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => null;
}

class _SignatureHelpProvider implements SignatureHelpProvider {
  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => null;
}

class _DocumentSymbolProvider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => null;
}

class _DefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => null;
}

class _DeclarationProvider implements DeclarationProvider {
  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async => null;
}

class _ReferenceProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => null;
}

class _RenameProvider implements RenameProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => null;
}

class _FormattingProvider implements DocumentFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async => null;
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

typedef _ServiceSet = ({
  CodeLensService codeLens,
  SignatureHelpService signatureHelp,
  DocumentSymbolService documentSymbol,
  DefinitionService definition,
  DeclarationService declaration,
  ReferenceService reference,
  RenameService rename,
});

/// Seven independently gated registries, all empty.
_ServiceSet _emptyServices() => (
  codeLens: CodeLensService(),
  signatureHelp: SignatureHelpService(),
  documentSymbol: DocumentSymbolService(),
  definition: DefinitionService(),
  declaration: DeclarationService(),
  reference: ReferenceService(),
  rename: RenameService(),
);

/// The same seven registries, each holding exactly one registration under
/// [selector] — so every converted key answers from one identical score.
_ServiceSet _servicesWith(LanguageSelector selector) {
  final _ServiceSet services = _emptyServices();
  services.codeLens.registry.register(
    selector: selector,
    provider: _CodeLensProvider(),
  );
  services.signatureHelp.registry.register(
    selector: selector,
    provider: _SignatureHelpProvider(),
  );
  services.documentSymbol.registry.register(
    selector: selector,
    provider: _DocumentSymbolProvider(),
  );
  services.definition.registry.register(
    selector: selector,
    provider: _DefinitionProvider(),
  );
  services.declaration.registry.register(
    selector: selector,
    provider: _DeclarationProvider(),
  );
  services.reference.registry.register(
    selector: selector,
    provider: _ReferenceProvider(),
  );
  services.rename.registry.register(
    selector: selector,
    provider: _RenameProvider(),
  );
  return services;
}

typedef _Harness = ({
  MonacoEditorController controller,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  required _ServiceSet services,
  String languageId = 'plaintext',
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: '',
    languageId: languageId,
    documentUri: _documentUri,
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        codeLensService: services.codeLens,
        signatureHelpService: services.signatureHelp,
        documentSymbolService: services.documentSymbol,
        definitionService: services.definition,
        declarationService: services.declaration,
        referenceService: services.reference,
        renameService: services.rename,
      ),
      height: 240,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

/// Reads every converted key out of the applied `ContextKeyService`.
Map<String, Object?> _keys(SemiCodeEditorStateOf state) =>
    state.appliedContextKeysForTest(_convertedKeys);

/// True when every converted key carries [expected].
bool _allKeys(SemiCodeEditorStateOf state, bool expected) {
  final Map<String, Object?> keys = _keys(state);
  expect(
    keys.keys.toSet(),
    _convertedKeys.toSet(),
    reason: 'the hook must report exactly the requested keys',
  );
  final Iterable<String> wrong = keys.entries
      .where((MapEntry<String, Object?> e) => e.value != expected)
      .map((MapEntry<String, Object?> e) => e.key);
  expect(
    wrong,
    isEmpty,
    reason:
        'expected every converted key to be $expected, but these differed: '
        '${wrong.join(', ')} — full map: $keys',
  );
  return true;
}

Future<void> _openMenu(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.shiftLeft,
  ], command: LogicalKeyboardKey.f10);
}

// ---------------------------------------------------------------------------
// Context keys
// ---------------------------------------------------------------------------

void main() {
  testWidgets('no provider keeps every converted key false', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      services: _emptyServices(),
    );

    _allKeys(harness.state, false);
  });

  testWidgets('a plain language-id registration opens every converted key', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      services: _servicesWith(const LanguageSelector.language('plaintext')),
    );

    _allKeys(harness.state, true);
  });

  testWidgets(
    'a glob-scoped registration that EXCLUDES this document keeps every key '
    'false (the legacy language-id walk would answer true)',
    (WidgetTester tester) async {
      // `LanguageSelector.matches` only knows the language id, so the legacy
      // `hasProvidersFor('plaintext')` answers `true` for this registration
      // even though its `globPattern` excludes `file:///work/lib/main.dart`;
      // upstream's score zeroes the whole filter when the pattern fails
      // (`languageSelector.ts:124` -> `language_features.dart:609-611`).
      final _Harness harness = await _pumpEditor(
        tester,
        services: _servicesWith(
          const LanguageSelector.filter(
            language: 'plaintext',
            globPattern: '**/other.dart',
          ),
        ),
      );

      _allKeys(harness.state, false);
    },
  );

  testWidgets(
    'a glob-scoped registration with NO language arm that MATCHES this '
    'document opens every key (the legacy walk would answer false)',
    (WidgetTester tester) async {
      // The reverse divergence: there is no `language` arm, so the legacy
      // `matches` cannot see the registration at all (it has neither a
      // language id nor a RegExp `pattern`) while the candidate score matches
      // the glob against the document's fs path (`/work/lib/main.dart`).
      final _Harness harness = await _pumpEditor(
        tester,
        services: _servicesWith(
          const LanguageSelector.globPattern('**/main.dart'),
        ),
      );

      _allKeys(harness.state, true);
    },
  );

  testWidgets('a scheme-scoped registration scores against documentUri', (
    WidgetTester tester,
  ) async {
    // `{scheme: 'file'}` carries no `language` at all: the legacy walk cannot
    // see it, the candidate path scores it 10 against `_documentUri`.
    final _Harness matching = await _pumpEditor(
      tester,
      services: _servicesWith(const LanguageSelector.filter(scheme: 'file')),
    );
    _allKeys(matching.state, true);
  });

  testWidgets('the keys re-evaluate on a language change', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      services: _servicesWith(const LanguageSelector.language('dart')),
    );
    // Registered for `dart` only, the editor starts as `plaintext`.
    _allKeys(harness.state, false);

    harness.controller.languageId = 'dart';
    await tester.pump();

    // `_keyContext()` rebuilds the map on the next read — the port's
    // equivalent of `codeEditorWidget.ts:2350` `onDidChangeModelLanguage`.
    _allKeys(harness.state, true);
  });

  testWidgets(
    'the keys re-evaluate on a language change but never leak a glob '
    'constraint (legacy would flip true here)',
    (WidgetTester tester) async {
      final _Harness harness = await _pumpEditor(
        tester,
        services: _servicesWith(
          const LanguageSelector.filter(
            language: 'dart',
            globPattern: '**/other.dart',
          ),
        ),
      );
      // Neither arm matches yet: the language differs.
      _allKeys(harness.state, false);

      harness.controller.languageId = 'dart';
      await tester.pump();

      // The language id now matches, but the glob still excludes this
      // document, so the candidate score stays 0. The language-id lookup
      // would flip to `true` here and ignore the pattern constraint.
      _allKeys(harness.state, false);
    },
  );

  testWidgets('the keys re-evaluate on a model change (setModel)', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      services: _servicesWith(
        const LanguageSelector.filter(
          language: 'dart',
          globPattern: '**/other.dart',
        ),
      ),
    );
    _allKeys(harness.state, false);

    // `setModel` is the port's `onDidChangeModel`; the optional `languageId`
    // is its `onDidChangeModelLanguage`. The controller does not take
    // ownership of a host-supplied document (`_ownsDocument = false`), so the
    // test disposes it.
    final Document replacement = Document.create('replacement');
    addTearDown(() {
      // Controller first (idempotent `_disposed` guard), then the document it
      // no longer owns — so `controller.dispose()` never sees a dead model.
      harness.controller.dispose();
      replacement.dispose();
    });
    harness.controller.setModel(replacement, languageId: 'dart');
    await tester.pump();

    _allKeys(harness.state, false);
  });

  testWidgets('both published spellings carry the same candidate value', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      services: _servicesWith(
        const LanguageSelector.filter(
          language: 'plaintext',
          globPattern: '**/other.dart',
        ),
      ),
    );
    final Map<String, Object?> keys = _keys(harness.state);

    expect(keys['editorHasDefinitionProvider'], keys['hasDefinitionProvider']);
    expect(keys['editorHasReferenceProvider'], keys['hasReferenceProvider']);
    expect(keys['editorHasCodeLensProvider'], keys['hasCodeLensProvider']);
    expect(
      keys['editorHasRenameProvider'],
      keys['hasRenameProvider'],
      reason:
          'the rename spellings are set by the controller '
          '(`monaco_editor_controller.dart`), not by `_buildKeyContext`',
    );
  });

  testWidgets('a missing rename service keeps hasRenameProvider false', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      languageId: 'plaintext',
      documentUri: _documentUri,
    );
    addTearDown(controller.dispose);
    final FocusNode focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      featureHost(
        SemiCodeEditor(controller: controller, focusNode: focus),
        height: 240,
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
      find.byType(SemiCodeEditor),
    );

    // `hasRenameProvider` is controller-owned: with no `RenameService`
    // pushed into it the key cannot open even though other services are
    // absent too.
    expect(
      state.appliedContextKeysForTest(const <String>[
        'editorHasRenameProvider',
        'hasRenameProvider',
      ]),
      <String, Object?>{
        'editorHasRenameProvider': false,
        'hasRenameProvider': false,
      },
    );
  });

  // -------------------------------------------------------------------------
  // Menu enablement (`_contextMenuItems`)
  // -------------------------------------------------------------------------

  testWidgets(
    'a matching glob registration enables the definition / reference / '
    'rename menu entries',
    (WidgetTester tester) async {
      final _Harness harness = await _pumpEditor(
        tester,
        services: _servicesWith(
          const LanguageSelector.globPattern('**/main.dart'),
        ),
      );
      await _openMenu(tester);

      expect(find.byKey(_menuKey), findsOneWidget);
      // A glob-only registration has no `language` arm, so the legacy
      // `hasProvidersFor` cannot see it and every gated entry stays hidden;
      // upstream binds them from `.has(model)` (`codeEditorWidget.ts:2410`,
      // `:2417`, `:2418`).
      expect(find.text('转到定义'), findsOneWidget);
      expect(find.text('速览定义'), findsOneWidget);
      expect(find.text('速览引用'), findsOneWidget);
      expect(find.text('重命名符号'), findsOneWidget);
      expect(harness.controller.hasRenameProvider, isTrue);
    },
  );

  testWidgets(
    'a non-matching glob registration hides the definition / reference / '
    'rename menu entries',
    (WidgetTester tester) async {
      // Complementary exclusion: the same registration cannot match a document
      // outside its glob, so `has(model)` stays false and the entries stay
      // hidden — the gate is a real score, not a presence check. The legacy
      // language-id walk would enable all three here.
      await _pumpEditor(
        tester,
        services: _servicesWith(
          const LanguageSelector.filter(
            language: 'plaintext',
            globPattern: '**/other.dart',
          ),
        ),
      );
      await _openMenu(tester);

      expect(find.byKey(_menuKey), findsOneWidget);
      expect(find.text('转到定义'), findsNothing);
      expect(find.text('速览定义'), findsNothing);
      expect(find.text('速览引用'), findsNothing);
      expect(find.text('重命名符号'), findsNothing);
    },
  );

  // -------------------------------------------------------------------------
  // `hasDocumentFormattingProvider` (controller-owned, upstream :2421)
  // -------------------------------------------------------------------------

  test('no formatting provider keeps hasDocumentFormattingProvider false', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      languageId: 'plaintext',
      documentUri: _documentUri,
      formattingService: DocumentFormattingService(),
    );
    addTearDown(controller.dispose);

    expect(controller.hasDocumentFormattingProvider, isFalse);
  });

  test(
    'a non-matching glob formatter keeps hasDocumentFormattingProvider false '
    '(the legacy language-id walk would answer true)',
    () {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'plaintext',
          globPattern: '**/other.dart',
        ),
        provider: _FormattingProvider(),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'plaintext',
        documentUri: _documentUri,
        formattingService: service,
      );
      addTearDown(controller.dispose);

      expect(controller.hasDocumentFormattingProvider, isFalse);
    },
  );

  test('a matching glob formatter opens hasDocumentFormattingProvider', () {
    final DocumentFormattingService service = DocumentFormattingService();
    service.registry.register(
      selector: const LanguageSelector.globPattern('**/main.dart'),
      provider: _FormattingProvider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      languageId: 'plaintext',
      documentUri: _documentUri,
      formattingService: service,
    );
    addTearDown(controller.dispose);

    // No `language` arm: the legacy `providersFor(languageId)` cannot see this
    // registration, while upstream `documentFormattingEditProvider.has(model)`
    // (`codeEditorWidget.ts:2421`) scores the glob against the document.
    expect(controller.hasDocumentFormattingProvider, isTrue);
  });

  test('hasDocumentFormattingProvider re-evaluates on a language change', () {
    final DocumentFormattingService service = DocumentFormattingService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FormattingProvider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      languageId: 'plaintext',
      documentUri: _documentUri,
      formattingService: service,
    );
    addTearDown(controller.dispose);

    expect(controller.hasDocumentFormattingProvider, isFalse);
    controller.languageId = 'dart';
    expect(controller.hasDocumentFormattingProvider, isTrue);
  });
}
