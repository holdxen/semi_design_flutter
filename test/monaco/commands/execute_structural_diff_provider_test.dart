// `_executeStructuralDiffProvider` — upstream-derived tests for the command
// contribution of `contrib/structuralDiff` (MON-CORE-19).
//
// Upstream (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/contrib/structuralDiff/common/structuralDiff.contribution.ts:17-40`
//     — `CommandsRegistry.registerCommand('_executeStructuralDiffProvider',
//     async (accessor, originalResource, modifiedResource) => ...)`: `assertType`
//     both arguments are URIs, resolve both models through
//     `ITextModelService.createModelReference`, run `StructuralDiffs.compute`
//     with `IEditorWorkerService`, `ITextResourceConfigurationService`,
//     `ILanguageFeaturesService.structuralDiffProvider` and
//     `CancellationToken.None`, and dispose the references in `finally`.
//   * `src/vs/workbench/api/common/extHostApiCommands.ts:387-391` — the API
//     command `vscode.executeStructuralDiffProvider` maps onto it with two
//     `Uri` arguments.
//   * `src/vs/editor/contrib/structuralDiff/test/common/structuralDiff.test.ts:499-537`
//     — `CommandsRegistry.getCommand('_executeStructuralDiffProvider')` plus the
//     "renderer command disposes model references after completion / on
//     resolution failure" pair (the `released` order).
//   * `src/vs/workbench/api/test/common/extHostStructuralDiff.test.ts:315-333`
//     — the two-URI scenario: a result comes back, `undefined` when no provider
//     answers, invalid arguments rejected before the internal command runs.
//
// The documents are the upstream fixtures (`const value = 1;\n` /
// `const value = 2;\n`, `structuralDiff.test.ts:37-38`), so the expected text
// change is the single character range `(1,15)-(1,16)` on both sides
// (`structuralDiff.test.ts:117-121`).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/structural_diff_command.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/document_diff_provider.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/structural_diff.dart';
import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _id = MonacoStructuralDiffCommands.executeStructuralDiffProvider;

/// `createTextModel` fixtures of `structuralDiff.test.ts:37-38`.
const String _originalText = 'const value = 1;\n';
const String _modifiedText = 'const value = 2;\n';

/// The changed character of the fixtures: `1` -> `2` at column 15
/// (`structuralDiff.test.ts:117-121`).
final Range _expectedChange = Range(1, 15, 1, 16);

String _rangeKey(IRange range) =>
    '${range.startLineNumber},${range.startColumn},'
    '${range.endLineNumber},${range.endColumn}';

/// Upstream test helper `createResult(context)` (`structuralDiff.test.ts:83-101`).
StructuralDiff _createResult(
  StructuralDiffContext context, {
  required Document originalDocument,
  required Document modifiedDocument,
}) => StructuralDiff(
  root: StructuralDiffNode(
    id: 'file',
    originalItem: StructuralDiffItem(
      name: 'file.ts',
      kind: 'file',
      range: originalDocument.getFullModelRange(),
    ),
    modifiedItem: StructuralDiffItem(
      name: 'file.ts',
      kind: 'file',
      range: modifiedDocument.getFullModelRange(),
    ),
    originalChanges: <StructuralDiffCoverage>[
      for (
        int textChangeIndex = 0;
        textChangeIndex < context.changes.length;
        textChangeIndex++
      )
        if (!Range.isEmpty(context.changes[textChangeIndex].originalRange))
          StructuralDiffCoverage(
            textChangeIndex: textChangeIndex,
            range: context.changes[textChangeIndex].originalRange,
            classification: StructuralDiffClassification.other,
          ),
    ],
    modifiedChanges: <StructuralDiffCoverage>[
      for (
        int textChangeIndex = 0;
        textChangeIndex < context.changes.length;
        textChangeIndex++
      )
        if (!Range.isEmpty(context.changes[textChangeIndex].modifiedRange))
          StructuralDiffCoverage(
            textChangeIndex: textChangeIndex,
            range: context.changes[textChangeIndex].modifiedRange,
            classification: StructuralDiffClassification.other,
          ),
    ],
    children: const <StructuralDiffNode>[],
  ),
  isIncomplete: false,
);

/// The upstream `provideStructuralDiff` mock of the renderer-command test
/// (`structuralDiff.test.ts:508-511`): answers with `createResult(context)`
/// unless [decline] is set, and records what it was called with.
class _RecordingProvider implements StructuralDiffProvider {
  _RecordingProvider({
    required this.originalDocument,
    required this.modifiedDocument,
    this.decline = false,
  });

  final Document originalDocument;
  final Document modifiedDocument;
  final bool decline;

  int calls = 0;
  StructuralDiffModel? lastOriginal;
  StructuralDiffModel? lastModified;
  StructuralDiffContext? lastContext;
  final Completer<void> called = Completer<void>();

  @override
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  ) {
    calls++;
    lastOriginal = originalModel;
    lastModified = modifiedModel;
    lastContext = context;
    if (!called.isCompleted) called.complete();
    if (decline) return null;
    return _createResult(
      context,
      originalDocument: originalDocument,
      modifiedDocument: modifiedDocument,
    );
  }
}

/// The port's mock `ITextModelService` (`structuralDiff.test.ts:503-517`):
/// resolves the two fixture URIs, records the releases of every temporary
/// reference and can fail one resolution like the upstream mock does.
class _ModelService {
  _ModelService(Map<String, StructuralDiffModel> models) : _models = models;

  final Map<String, StructuralDiffModel> _models;

  /// Upstream's `released: URI[]` (`structuralDiff.test.ts:505`).
  final List<String> released = <String>[];
  final List<String> resolved = <String>[];

  /// Resources whose resolution throws (the upstream
  /// `Cannot resolve modified document` mock).
  final Set<String> failing = <String>{};

  StructuralDiffModelReference? resolve(Uri resource) {
    final String uri = resource.toString();
    if (failing.contains(uri)) {
      throw StateError('Cannot resolve modified document');
    }
    final StructuralDiffModel? model = _models[uri];
    if (model == null) return null;
    resolved.add(uri);
    return StructuralDiffModelReference(
      model,
      onDispose: () => released.add(uri),
    );
  }
}

({StructuralDiffCommand command, _ModelService service}) _installCommand(
  MonacoEditorController controller, {
  StructuralDiffService? registry,
  StructuralDiffTextDiffComputer? textDiffComputer,
  Object? Function()? maxComputationTimeSetting,
}) {
  final _ModelService service = _ModelService(<String, StructuralDiffModel>{
    'original:/file.ts': StructuralDiffModel(
      id: 'original:/file.ts',
      document: Document.create(_originalText),
      languageId: 'dart',
    ),
    'modified:/file.ts': StructuralDiffModel(
      id: 'modified:/file.ts',
      document: Document.create(_modifiedText),
      languageId: 'dart',
    ),
  });
  final StructuralDiffCommand command = StructuralDiffCommand(
    service: registry ?? StructuralDiffService(),
    resolveModel: service.resolve,
    textDiffComputer: textDiffComputer,
    maxComputationTimeSetting: maxComputationTimeSetting,
  );
  controller.structuralDiffCommand = command;
  return (command: command, service: service);
}

void main() {
  final Uri originalUri = Uri.parse('original:/file.ts');
  final Uri modifiedUri = Uri.parse('modified:/file.ts');

  group('catalog metadata', () {
    test('is present, hidden and unreachable from quick command', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(_id);
      expect(metadata, isNotNull);
      expect(metadata!.id, _id);
      expect(metadata.title, '执行结构化差异提供程序');
      expect(metadata.category, '差异');
      expect(
        metadata.aliases,
        contains('Execute Structural Diff Provider'),
      );
      // Internal `CommandsRegistry` command: a palette row cannot supply the
      // two URIs, and upstream registers no menu item for it.
      expect(metadata.showInQuickAccess, isFalse);
      expect(
        MonacoCommandCatalog.availableCommands(
          <MonacoCommandMetadata>[metadata],
          availableIds: <String>{_id},
        ),
        isEmpty,
      );
      // Upstream has no default keybinding for the command
      // (`structuralDiff.contribution.ts` registers no keybinding).
      for (final MonacoOperatingSystem os in <MonacoOperatingSystem>[
        MonacoOperatingSystem.mac,
        MonacoOperatingSystem.linux,
        MonacoOperatingSystem.windows,
      ]) {
        expect(
          defaultMonacoKeybindings(os: os)
              .where((KeybindingRule rule) => rule.commandId == _id),
          isEmpty,
          reason: 'no default keybinding on $os',
        );
      }
    });
  });

  group('controller command', () {
    test('is registered on every controller and reachable through executeCommand', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      expect(controller.registeredCommandIds, contains(_id));
      expect(
        controller.commandMetadata
            .map((MonacoCommandMetadata d) => d.id)
            .contains(_id),
        isTrue,
      );
      final _RecordingProvider provider = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      _installCommand(controller, registry: registry);
      expect(
        controller.executeCommand(_id, <Uri>[originalUri, modifiedUri]),
        isTrue,
      );
      await provider.called.future;
      expect(provider.calls, 1);
      expect(provider.lastOriginal!.id, 'original:/file.ts');
      expect(provider.lastModified!.id, 'modified:/file.ts');
    });

    test('stays available on a read-only controller (no precondition)', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        options: MonacoEditorOptions().copyWith(readOnly: true),
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      expect(controller.registeredCommandIds, contains(_id));
      final _RecordingProvider provider = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      _installCommand(controller, registry: registry);
      expect(
        controller.executeCommand(_id, <Uri>[originalUri, modifiedUri]),
        isTrue,
      );
      await provider.called.future;
      expect(provider.calls, 1);
    });

    test('drops an argument that is not the [Uri, Uri] pair (assertType)', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final _RecordingProvider provider = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final ({StructuralDiffCommand command, _ModelService service}) installed =
          _installCommand(controller, registry: registry);
      // `assertType(URI.isUri(originalResource))` /
      // `assertType(URI.isUri(modifiedResource))`: the handler stays
      // registered, but an invocation it cannot type-check never resolves a
      // model or reaches a provider (the port's synchronous-handler
      // equivalent of upstream's rejected `executeCommand` promise).
      final List<Object?> badArguments = <Object?>[
        null,
        'original:/file.ts',
        <Uri>[originalUri],
        <Object?>[originalUri, 'modified:/file.ts'],
        <Object?>[originalUri, modifiedUri, originalUri],
      ];
      for (final Object? argument in badArguments) {
        expect(controller.executeCommand(_id, argument), isTrue);
      }
      await pumpEventQueue();
      expect(provider.calls, 0);
      expect(installed.service.resolved, isEmpty);
      expect(installed.service.released, isEmpty);
    });

    test('uses the host-installed command object instead of the default', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final _RecordingProvider provider = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final ({StructuralDiffCommand command, _ModelService service}) installed =
          _installCommand(controller, registry: registry);
      expect(identical(controller.structuralDiffCommand, installed.command), isTrue);
      expect(
        controller.executeCommand(_id, <Uri>[originalUri, modifiedUri]),
        isTrue,
      );
      await provider.called.future;
      expect(installed.service.resolved, <String>[
        'original:/file.ts',
        'modified:/file.ts',
      ]);
    });
  });

  group('compute result (extHostStructuralDiff.test.ts two-URI scenario)', () {
    test('returns the structural diff of the two documents', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final Document originalDocument = Document.create(_originalText);
      final Document modifiedDocument = Document.create(_modifiedText);
      final _RecordingProvider provider = _RecordingProvider(
        originalDocument: originalDocument,
        modifiedDocument: modifiedDocument,
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      _installCommand(controller, registry: registry);
      final StructuralDiffResult? result = await controller
          .executeStructuralDiffProvider(originalUri, modifiedUri);
      expect(result, isNotNull);
      expect(provider.calls, 1);
      // The context is the upstream `expectedContext` of
      // `structuralDiff.test.ts:117-121`.
      expect(result!.context.changes, hasLength(1));
      expect(
        _rangeKey(result.context.changes.single.originalRange),
        _rangeKey(_expectedChange),
      );
      expect(
        _rangeKey(result.context.changes.single.modifiedRange),
        _rangeKey(_expectedChange),
      );
      // The result is `createResult(context)` wrapped with that context, like
      // `structuralDiff.test.ts:126-129` (`{ ...createResult(expectedContext),
      // context: expectedContext }`).
      expect(result.isIncomplete, isFalse);
      expect(result.root.id, 'file');
      expect(result.root.originalItem!.name, 'file.ts');
      expect(result.root.originalItem!.kind, 'file');
      expect(
        _rangeKey(result.root.originalItem!.range),
        _rangeKey(originalDocument.getFullModelRange()),
      );
      expect(
        _rangeKey(result.root.modifiedItem!.range),
        _rangeKey(modifiedDocument.getFullModelRange()),
      );
      expect(result.root.children, isEmpty);
      expect(result.root.originalChanges, hasLength(1));
      expect(result.root.originalChanges.single.textChangeIndex, 0);
      expect(
        result.root.originalChanges.single.classification,
        StructuralDiffClassification.other,
      );
      expect(
        _rangeKey(result.root.originalChanges.single.range),
        _rangeKey(_expectedChange),
      );
      expect(result.root.modifiedChanges, hasLength(1));
      expect(
        _rangeKey(result.root.modifiedChanges.single.range),
        _rangeKey(_expectedChange),
      );
    });

    test('resolves to null when no provider supplies a result', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      // No providers at all (`extHostStructuralDiff.test.ts:315-319`), and a
      // registry whose provider declines (`structuralDiff.test.ts:136-146`).
      _installCommand(controller);
      expect(
        await controller.executeStructuralDiffProvider(originalUri, modifiedUri),
        isNull,
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: _RecordingProvider(
          originalDocument: Document.create(_originalText),
          modifiedDocument: Document.create(_modifiedText),
          decline: true,
        ),
      );
      _installCommand(controller, registry: registry);
      expect(
        await controller.executeStructuralDiffProvider(originalUri, modifiedUri),
        isNull,
      );
    });

    test('fails when a resource cannot be resolved', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final _ModelService service = _ModelService(
        <String, StructuralDiffModel>{
          'original:/file.ts': StructuralDiffModel(
            id: 'original:/file.ts',
            document: Document.create(_originalText),
            languageId: 'dart',
          ),
        },
      );
      controller.structuralDiffCommand = StructuralDiffCommand(
        service: StructuralDiffService(),
        resolveModel: service.resolve,
      );
      await expectLater(
        controller.executeStructuralDiffProvider(originalUri, modifiedUri),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('modified:/file.ts'),
          ),
        ),
      );
      // The original reference was already acquired, so the `finally` releases
      // it even though the modified document never resolved (the upstream
      // `released == [original.uri]` half of `structuralDiff.test.ts:510-537`).
      expect(service.released, <String>['original:/file.ts']);
    });
  });

  group('provider registry selection', () {
    test('selects providers by the modified model language', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final _RecordingProvider wrongLanguage = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('other-language'),
        provider: wrongLanguage,
      );
      _installCommand(controller, registry: registry);
      expect(
        await controller.executeStructuralDiffProvider(originalUri, modifiedUri),
        isNull,
      );
      expect(wrongLanguage.calls, 0);
    });

    test('uses the builtin provider path when no custom provider is registered', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final _RecordingProvider builtin = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart', isBuiltin: true),
        provider: builtin,
      );
      _installCommand(controller, registry: registry);
      final StructuralDiffResult? result = await controller
          .executeStructuralDiffProvider(originalUri, modifiedUri);
      expect(result, isNotNull);
      expect(builtin.calls, 1);
      // A custom provider wins over the builtin one of the same language
      // (`languageFeatureRegistry.ts:210-232`, mirrored by
      // `structural_diff_builtin_test.dart`).
      final _RecordingProvider custom = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: custom,
      );
      final StructuralDiffResult? withCustom = await controller
          .executeStructuralDiffProvider(originalUri, modifiedUri);
      expect(withCustom, isNotNull);
      expect(custom.calls, 1);
      expect(builtin.calls, 1, reason: 'the builtin provider was skipped');
    });
  });

  group('model references (structuralDiff.test.ts:499-537)', () {
    test('releases both references after completion, in acquisition order', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final registry = StructuralDiffService();
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: _RecordingProvider(
          originalDocument: Document.create(_originalText),
          modifiedDocument: Document.create(_modifiedText),
        ),
      );
      final ({StructuralDiffCommand command, _ModelService service}) installed =
          _installCommand(controller, registry: registry);
      final StructuralDiffResult? result = await controller
          .executeStructuralDiffProvider(originalUri, modifiedUri);
      expect(result, isNotNull);
      // Upstream `deepStrictEqual(released, [original.uri, modified.uri])`.
      expect(installed.service.released, <String>[
        'original:/file.ts',
        'modified:/file.ts',
      ]);
    });

    test('releases the original reference when resolving the modified document fails', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final _ModelService service = _ModelService(
        <String, StructuralDiffModel>{
          'original:/file.ts': StructuralDiffModel(
            id: 'original:/file.ts',
            document: Document.create(_originalText),
            languageId: 'dart',
          ),
          'modified:/file.ts': StructuralDiffModel(
            id: 'modified:/file.ts',
            document: Document.create(_modifiedText),
            languageId: 'dart',
          ),
        },
      );
      service.failing.add('modified:/file.ts');
      controller.structuralDiffCommand = StructuralDiffCommand(
        service: StructuralDiffService(),
        resolveModel: service.resolve,
      );
      // Upstream `assert.rejects(result, /Cannot resolve modified document/)`
      // with `released == [original.uri]`: the reference acquired first is
      // released by the `finally` even though the second resolution failed.
      await expectLater(
        controller.executeStructuralDiffProvider(originalUri, modifiedUri),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('Cannot resolve modified document'),
          ),
        ),
      );
      expect(service.released, <String>['original:/file.ts']);
    });

    test('reports a resolution failure fired through the command handler', () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final _ModelService service = _ModelService(
        <String, StructuralDiffModel>{
          'original:/file.ts': StructuralDiffModel(
            id: 'original:/file.ts',
            document: Document.create(_originalText),
            languageId: 'dart',
          ),
        },
      );
      final List<Object?> unexpected = <Object?>[];
      final void Function(Object)? previous = StructuralDiffs.onUnexpectedError;
      StructuralDiffs.onUnexpectedError = unexpected.add;
      addTearDown(() => StructuralDiffs.onUnexpectedError = previous);
      controller.structuralDiffCommand = StructuralDiffCommand(
        service: StructuralDiffService(),
        resolveModel: service.resolve,
      );
      expect(
        controller.executeCommand(_id, <Uri>[originalUri, modifiedUri]),
        isTrue,
      );
      await pumpEventQueue();
      expect(unexpected, hasLength(1));
      expect(unexpected.single, isA<StateError>());
      expect(service.released, <String>['original:/file.ts']);
    });
  });

  group('diffEditor.maxComputationTime (ITextResourceConfigurationService)', () {
    // `structuralDiff.test.ts:419-426`'s table: undefined -> 5000, 1234 ->
    // 1234, 0 -> 0, 'nonsense' -> 5000.
    Future<List<int>> budgetsFor(Object? setting) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'unrelated',
        languageId: 'dart',
        options: setting == null
            ? null
            : MonacoEditorOptions().copyWith(
                extraOptions: <String, Object?>{
                  'diffEditor.maxComputationTime': setting,
                },
              ),
      );
      addTearDown(controller.dispose);
      // The controller's own command reads the port's configuration seam
      // (`MonacoEditorOptions.optionValue('diffEditor.maxComputationTime')`,
      // i.e. `extraOptions[...]`, null when the host never set it) — the
      // `ITextResourceConfigurationService.getValue(modified.uri, ...)` stand-in.
      expect(controller.structuralDiffCommand.maxComputationTimeSetting!(), setting);
      final List<int> budgets = <int>[];
      final registry = StructuralDiffService();
      // A declining provider keeps the run alive long enough to reach the
      // text-diff computer (the registry must not be empty).
      registry.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: _RecordingProvider(
          originalDocument: Document.create(_originalText),
          modifiedDocument: Document.create(_modifiedText),
          decline: true,
        ),
      );
      _installCommand(
        controller,
        registry: registry,
        maxComputationTimeSetting: () => controller.options.optionValue(
          'diffEditor.maxComputationTime',
        ),
        textDiffComputer: (
          StructuralDiffModel originalModel,
          StructuralDiffModel modifiedModel,
          IDocumentDiffProviderOptions options,
          CancellationToken token,
        ) async {
          budgets.add(options.maxComputationTimeMs);
          return const DocumentDiff(
            identical: false,
            quitEarly: false,
            changes: <DetailedLineRangeMapping>[],
            moves: <MovedText>[],
          );
        },
      );
      expect(
        await controller.executeStructuralDiffProvider(originalUri, modifiedUri),
        isNull,
      );
      return budgets;
    }

    test('reads the setting like the upstream configuration service', () async {
      expect(await budgetsFor(null), <int>[5000]);
      expect(await budgetsFor(1234), <int>[1234]);
      expect(await budgetsFor(0), <int>[0]);
      expect(await budgetsFor('nonsense'), <int>[5000]);
    });
  });

  group('runtime wiring (MON-CORE-19)', () {
    test('a runtime-attached controller runs the command against runtime.services.structuralDiff', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      addTearDown(runtime.dispose);
      final MonacoEditorController controller = runtime.createController(
        text: _originalText,
        languageId: 'dart',
        documentName: 'original.ts',
      );
      addTearDown(controller.dispose);
      expect(controller.registeredCommandIds, contains(_id));

      final _RecordingProvider provider = _RecordingProvider(
        originalDocument: Document.create(_originalText),
        modifiedDocument: Document.create(_modifiedText),
      );
      runtime.services.structuralDiff.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final Document modifiedDocument = Document.create(_modifiedText);
      final String modifiedResource = runtime.registerModel(
        modifiedDocument,
        uri: 'inmemory://model/modified.ts',
        languageId: 'dart',
      );
      final Uri originalResource = Uri.parse(controller.documentUri!);
      final Uri modifiedUri = Uri.parse(modifiedResource);
      final int attachedBefore = runtime.attachedModels.length;
      final int registeredBefore = runtime.registeredModels.length;

      expect(
        controller.executeCommand(_id, <Uri>[originalResource, modifiedUri]),
        isTrue,
      );
      await provider.called.future;
      expect(provider.calls, 1);
      expect(provider.lastOriginal!.id, originalResource.toString());
      expect(provider.lastModified!.id, modifiedResource);

      final StructuralDiffResult? result = await controller
          .executeStructuralDiffProvider(originalResource, modifiedUri);
      expect(result, isNotNull);
      expect(result!.context.changes, hasLength(1));
      expect(
        _rangeKey(result.context.changes.single.originalRange),
        _rangeKey(_expectedChange),
      );

      // The temporary references never touch the runtime's model registries
      // (the port's `Document` has no reference count): nothing is added,
      // removed or disposed by the command.
      expect(runtime.attachedModels, hasLength(attachedBefore));
      expect(runtime.registeredModels, hasLength(registeredBefore));
      expect(controller.model.isDisposed, isFalse);
      expect(modifiedDocument.isDisposed, isFalse);
    });

    test('detaching restores the controller command and drops the runtime one', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      addTearDown(runtime.dispose);
      final MonacoEditorController controller = runtime.createController(
        text: 'foo bar',
        languageId: 'dart',
        documentName: 'original.ts',
      );
      addTearDown(controller.dispose);
      final StructuralDiffCommand installed = controller.structuralDiffCommand;
      expect(installed, isNotNull);
      runtime.detach(controller);
      // The controller is back on a command it owns: the runtime's registry is
      // no longer consulted, so the run resolves to no providers.
      expect(identical(controller.structuralDiffCommand, installed), isFalse);
      expect(
        await controller.executeStructuralDiffProvider(
          Uri.parse(controller.documentUri!),
          Uri.parse(controller.documentUri!),
        ),
        isNull,
      );
    });
  });
}
