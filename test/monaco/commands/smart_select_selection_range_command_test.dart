// `_executeSelectionRangeProvider` — the internal command registered by
// `src/vs/editor/contrib/smartSelect/browser/smartSelect.ts` (`bfbf12b35b9`):
//
//   CommandsRegistry.registerCommand('_executeSelectionRangeProvider', ...)
//
// It is the bridge behind `vscode.executeSelectionRangeProvider`
// (`src/vs/workbench/api/common/extHostApiCommands.ts`) and calls
// `provideSelectionRanges(registry, model, positions, options, token)` with
// `selectLeadingAndTrailingWhitespace: true`, `selectSubwords: true` and
// `CancellationToken.None` (the `SelectionRangesOptions` defaults).
//
// Upstream the handler resolves the feature registry and the text model from
// the services accessor; the port's controller already owns the model and the
// runtime-attached `SelectionRangeService`, so the command argument is only the
// positions array (`assertType(isArrayOf(positions, p => Position.isIPosition(p))`
// upstream, which the controller validates the same way).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// `mockJSMode`'s `wordPattern` from the upstream `smartSelect.test.ts` setup.
const String mockJSWordPattern =
    r'''(-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\=\+\[\{\]\}\\\;\:\'\"\,\.\<\>\/\?\s]+)''';

/// `mockJSMode`'s `brackets` from the upstream `smartSelect.test.ts` setup.
const List<CharacterPair> mockJSBrackets = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair('{', '}'),
  CharacterPair('[', ']'),
];

const LanguageConfiguration mockJSLanguageConfiguration = LanguageConfiguration(
  brackets: mockJSBrackets,
  wordPattern: mockJSWordPattern,
);

LanguageConfigurationRegistry _mockJSLanguages() =>
    LanguageConfigurationRegistry()
      ..register('mockJSMode', mockJSLanguageConfiguration);

/// Records the queries the command routes through `SelectionRangeService`.
class _RecordingSelectionRangeProvider implements SelectionRangeProvider {
  int calls = 0;
  List<Position>? lastPositions;

  /// Completes on the first `provideSelectionRanges` call.
  final Completer<void> called = Completer<void>();

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    calls++;
    lastPositions = List<Position>.of(positions);
    if (!called.isCompleted) called.complete();
    return null;
  }
}

SelectionRangeService _recordingService(_RecordingSelectionRangeProvider p) {
  final SelectionRangeService service = SelectionRangeService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: p,
  );
  return service;
}

void main() {
  const String id = MonacoSmartSelectCommands.executeSelectionRangeProvider;

  group('catalog metadata', () {
    test('is present, hidden and unreachable from quick command', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(id);
      expect(metadata, isNotNull);
      expect(metadata!.id, id);
      expect(metadata.title, '执行选区范围提供程序');
      expect(metadata.category, '选择');
      expect(metadata.aliases, contains('Execute Selection Range Provider'));
      // Internal `CommandsRegistry` command: a palette row cannot supply the
      // positions argument, so it stays out of quick access.
      expect(metadata.showInQuickAccess, isFalse);
      expect(
        MonacoCommandCatalog.availableCommands(
          <MonacoCommandMetadata>[metadata],
          availableIds: <String>{id},
        ),
        isEmpty,
      );
    });
  });

  group('controller command', () {
    test('is registered and runs on a read-only controller', () async {
      final _RecordingSelectionRangeProvider recorder =
          _RecordingSelectionRangeProvider();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo(bar)',
        options: MonacoEditorOptions().copyWith(readOnly: true),
        selectionRangeService: _recordingService(recorder),
      );
      addTearDown(controller.dispose);
      expect(controller.registeredCommandIds, contains(id));
      expect(
        controller.commandMetadata.map((MonacoCommandMetadata d) => d.id),
        contains(id),
      );
      // `smartSelect.ts` registers the command without a precondition, so it
      // is not gated by `writable`.
      expect(
        controller.executeCommand(id, <Position>[const Position(1, 5)]),
        isTrue,
      );
      await recorder.called.future;
      expect(recorder.calls, 1);
    });

    test(
      'queries the attached SelectionRangeService with the positions',
      () async {
        final _RecordingSelectionRangeProvider recorder =
            _RecordingSelectionRangeProvider();
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar',
          selectionRangeService: _recordingService(recorder),
        );
        addTearDown(controller.dispose);
        expect(
          controller.executeCommand(id, <Position>[const Position(1, 2)]),
          isTrue,
        );
        await recorder.called.future;
        expect(recorder.calls, 1);
        expect(recorder.lastPositions, <Position>[const Position(1, 2)]);
      },
    );

    test('ignores an argument that is not a list of positions', () async {
      final _RecordingSelectionRangeProvider recorder =
          _RecordingSelectionRangeProvider();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        selectionRangeService: _recordingService(recorder),
      );
      addTearDown(controller.dispose);
      // The command handler stays registered, but an invalid argument (the
      // upstream `assertType` case) is a no-op in the port.
      expect(controller.executeCommand(id, 'foo bar'), isTrue);
      expect(controller.executeCommand(id, <Object>['nope']), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(recorder.calls, 0);
    });
  });

  group('upstream-derived chains', () {
    test(
      'returns the smartSelect.test.ts #1 chain for position (3,20)',
      () async {
        final MonacoEditorController controller = MonacoEditorController(
          text: <String>[
            'function a(bar, foo){',
            '\tif (bar) {',
            '\t\treturn (bar + (2 * foo))',
            '\t}',
            '}',
          ].join('\n'),
          languageId: 'mockJSMode',
          languageConfigurations: _mockJSLanguages(),
        );
        addTearDown(controller.dispose);
        final List<List<Range>> chains = await controller
            .executeSelectionRangeProvider(<Position>[const Position(3, 20)]);
        expect(chains, hasLength(1));
        // The expected chain is the verbatim `getRangesToPosition #1`
        // expectation, reversed from upstream's outermost-first list because
        // `provideSelectionRanges` returns innermost-first.
        expect(
          <String>[for (final Range range in chains.single) range.toString()],
          <String>[
            '[3,18 -> 3,25]', // () inside
            '[3,17 -> 3,26]', // () outside
            '[3,11 -> 3,26]', // () inside
            '[3,10 -> 3,27]', // () outside
            '[3,3 -> 3,27]', // line w/o triva
            '[3,1 -> 3,27]', // line w/ triva
            '[2,12 -> 4,2]',
            '[2,11 -> 4,3]',
            '[2,2 -> 4,3]',
            '[2,1 -> 4,3]', // block
            '[2,1 -> 4,3]',
            '[1,22 -> 5,1]', // {} inside
            '[1,21 -> 5,2]', // {} outside
            '[1,1 -> 5,2]', // all
          ],
        );
      },
    );
  });

  group('default keybindings', () {
    test('has no default keybinding (upstream registers none)', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        expect(
          rules.where((KeybindingRule rule) => rule.commandId == id),
          isEmpty,
          reason: '$os must not bind the internal command',
        );
      }
    });
  });
}
