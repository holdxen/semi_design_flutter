// Linked editing (`contrib/linkedEditing/browser/linkedEditing.ts`).
//
// The controller-level behavior pins the upstream `LinkedEditingContribution`:
// casing session creation on cursor/selection updates, the provider contract
// (null/empty/failing providers and ranges not containing the cursor), mirror
// synchronization (insert/delete/selection/paste/length changes), the word
// pattern stop conditions, undo grouping, multi-cursor and read-only handling,
// cancellation and the `editor.action.linkedEditing` /
// `cancelLinkedEditingInput` commands.
//
// Most sync cases mirror upstream
// `src/vs/editor/contrib/linkedEditing/test/browser/linkedEditing.test.ts`
// (state `<ooo></ooo>` with a word provider that returns all whole-word
// matches). The upstream multi-edit cases (`Quick inserts ...`) are reproduced
// by issuing edit operations before awaiting synchronization.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart'
    show WordAtPosition, defaultWordPattern, getWordAtPosition;
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart'
    show FindMatch;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_model_search.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/word_character_classifier.dart'
    show usualWordSeparators;

const String _lang = 'linkedEditingTestLang';
const String _state = '<ooo></ooo>';

/// Upstream test provider: return every whole-word match of the word at the
/// cursor, optionally with a response-level `wordPattern`.
class _WordProvider implements LinkedEditingRangeProvider {
  _WordProvider({
    this.responseWordPattern,
    this.wordPatternSource,
    this.wordPattern = r'[a-zA-Z]+',
    this.rangesOverride,
    this.throwError = false,
  });

  final RegExp? responseWordPattern;
  final String? wordPatternSource;
  final String wordPattern;
  final List<Range>? rangesOverride;
  final bool throwError;

  int calls = 0;
  Position? lastPosition;
  final List<CancellationToken> tokens = <CancellationToken>[];

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    lastPosition = position;
    tokens.add(token);
    if (throwError) throw StateError('linked editing provider failed');
    if (rangesOverride != null) {
      return _ranges(rangesOverride!);
    }
    final WordAtPosition? word = getWordAtPosition(
      model,
      position,
      wordPattern: wordPattern,
    );
    if (word == null) return _ranges(const <Range>[]);
    final List<FindMatch> matches = TextModelSearch.findMatches(
      model,
      SearchParams(word.word, false, true, usualWordSeparators),
      model.getFullModelRange(),
      false,
      999,
    );
    return _ranges(<Range>[for (final FindMatch match in matches) match.range]);
  }

  LinkedEditingRanges _ranges(List<Range> ranges) {
    if (wordPatternSource != null) {
      return LinkedEditingRanges.fromSource(
        ranges: ranges,
        wordPattern: responseWordPattern,
        wordPatternSource: wordPatternSource,
      );
    }
    return LinkedEditingRanges(
      ranges: ranges,
      wordPattern: responseWordPattern,
    );
  }
}

/// Provider whose answer is completed by the test; used to pin cancellation
/// and stale-result dropping.
class _PendingProvider implements LinkedEditingRangeProvider {
  final List<Completer<LinkedEditingRanges?>> completers =
      <Completer<LinkedEditingRanges?>>[];
  final List<CancellationToken> tokens = <CancellationToken>[];

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    tokens.add(token);
    final Completer<LinkedEditingRanges?> completer =
        Completer<LinkedEditingRanges?>();
    completers.add(completer);
    return completer.future;
  }
}

/// Provider that always answers `null`.
class _NullProvider implements LinkedEditingRangeProvider {
  int calls = 0;

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return null;
  }
}

/// Rename provider used only to satisfy the upstream `editor.action.linkedEditing`
/// precondition (`writable && hasRenameProvider`).
class _NoopRenameProvider implements RenameProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => null;
}

RenameService _renameService({String languageId = _lang}) {
  final RenameService service = RenameService();
  service.registry.register(
    selector: LanguageSelector.language(languageId),
    provider: _NoopRenameProvider(),
  );
  return service;
}

LanguageConfigurationRegistry _configs({String wordPattern = r'[a-zA-Z]+'}) =>
    LanguageConfigurationRegistry()
      ..register(
        _lang,
        LanguageConfiguration(wordPattern: wordPattern),
      );

MonacoEditorController _controller({
  String text = _state,
  String languageId = _lang,
  bool linkedEditing = true,
  bool renameOnType = false,
  bool readOnly = false,
  bool withRenameProvider = true,
  LanguageConfigurationRegistry? languageConfigurations,
}) => MonacoEditorController(
  text: text,
  languageId: languageId,
  options: MonacoEditorOptions(
    readOnly: readOnly,
    extraOptions: <String, Object?>{
      'linkedEditing': linkedEditing,
      'renameOnType': renameOnType,
    },
  ),
  renameService: withRenameProvider ? _renameService() : null,
  languageConfigurations: languageConfigurations ?? _configs(),
);

_WordProvider _register(
  MonacoEditorController controller, {
  RegExp? responseWordPattern,
  String? wordPatternSource,
  String wordPattern = r'[a-zA-Z]+',
  List<Range>? rangesOverride,
  bool throwError = false,
  LinkedEditingRangeService? service,
  int priority = 10,
}) {
  final _WordProvider provider = _WordProvider(
    responseWordPattern: responseWordPattern,
    wordPatternSource: wordPatternSource,
    wordPattern: wordPattern,
    rangesOverride: rangesOverride,
    throwError: throwError,
  );
  (service ?? controller.linkedEditingRangeService).registry.register(
    selector: const LanguageSelector.language(_lang),
    provider: provider,
    priority: priority,
  );
  return provider;
}

int _offset(MonacoEditorController controller, int line, int column) =>
    controller.model.getOffsetAt(line, column);

Future<void> _moveTo(
  MonacoEditorController controller,
  int line,
  int column,
) async {
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(line, column)),
  ]);
  await controller.linkedEditing.settled;
}

Future<void> _select(
  MonacoEditorController controller,
  int startLine,
  int startColumn,
  int endLine,
  int endColumn,
) async {
  controller.setSelections(<Selection>[
    Selection(startLine, startColumn, endLine, endColumn),
  ]);
  await controller.linkedEditing.settled;
}

/// Types [text] at the primary cursor, replacing the selection when there is
/// one (the platform input path: full text plus offsets, M2 semantics).
Future<void> _type(MonacoEditorController controller, String text) async {
  final Selection selection = controller.primarySelection;
  final String oldValue = controller.value;
  final int start = _offset(
    controller,
    selection.startLineNumber,
    selection.startColumn,
  );
  final int end = _offset(
    controller,
    selection.endLineNumber,
    selection.endColumn,
  );
  final String next = oldValue.substring(0, start) + text + oldValue.substring(end);
  final int caret = start + text.length;
  controller.applyTextInput(
    next,
    selectionAnchorOffset: caret,
    selectionExtentOffset: caret,
  );
  await controller.linkedEditing.settled;
}

Future<void> _runCommand(
  MonacoEditorController controller,
  String commandId,
) async {
  controller.executeCommand(commandId);
  await controller.linkedEditing.settled;
}

/// Registers the word provider, positions the cursor at [line]:[column] and
/// waits for the session query.
Future<({MonacoEditorController controller, _WordProvider provider})>
_session({
  String text = _state,
  int line = 1,
  int column = 2,
  bool linkedEditing = true,
  bool renameOnType = false,
  bool readOnly = false,
  RegExp? responseWordPattern,
  String wordPattern = r'[a-zA-Z]+',
  String languageWordPattern = r'[a-zA-Z]+',
}) async {
  final MonacoEditorController controller = _controller(
    text: text,
    linkedEditing: linkedEditing,
    renameOnType: renameOnType,
    readOnly: readOnly,
    languageConfigurations: _configs(wordPattern: languageWordPattern),
  );
  final _WordProvider provider = _register(
    controller,
    responseWordPattern: responseWordPattern,
    wordPattern: wordPattern,
  );
  await _moveTo(controller, line, column);
  return (controller: controller, provider: provider);
}

List<Range> _ranges(MonacoEditorController controller) =>
    controller.linkedEditingRanges;

void main() {
  group('hasRenameProvider context key', () {
    test('is false without a rename service and follows provider registration',
        () {
      final MonacoEditorController controller = _controller(
        withRenameProvider: false,
      );
      addTearDown(controller.dispose);
      final ContextKeyService context = ContextKeyService();
      controller.applyContextKeys(context);
      expect(controller.hasRenameProvider, isFalse);
      expect(context.getBool('editorHasRenameProvider'), isFalse);
      expect(context.getBool('hasRenameProvider'), isFalse);

      final RenameService service = RenameService();
      controller.renameService = service;
      controller.applyContextKeys(context);
      expect(controller.hasRenameProvider, isFalse);

      final MonacoDisposable disposeProvider = service.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: _NoopRenameProvider(),
      );
      controller.applyContextKeys(context);
      expect(controller.hasRenameProvider, isTrue);
      expect(context.getBool('editorHasRenameProvider'), isTrue);
      expect(context.getBool('hasRenameProvider'), isTrue);

      disposeProvider();
      controller.applyContextKeys(context);
      expect(controller.hasRenameProvider, isFalse);
      expect(context.getBool('editorHasRenameProvider'), isFalse);
    });

    test('follows the current language', () {
      final MonacoEditorController controller = _controller(
        languageId: 'plaintext',
        linkedEditing: false,
      );
      addTearDown(controller.dispose);
      expect(controller.hasRenameProvider, isFalse);
      controller.languageId = _lang;
      expect(controller.hasRenameProvider, isTrue);
    });

    test('editor.action.linkedEditing is a no-op without a rename provider',
        () async {
      final MonacoEditorController controller = _controller(
        withRenameProvider: false,
      );
      addTearDown(controller.dispose);
      final _WordProvider provider = _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);

      // Cancel the option-enabled session, then verify the action cannot
      // restart it without a rename provider (upstream's `writable &&
      // hasRenameProvider` precondition).
      expect(controller.executeCommand('cancelLinkedEditingInput'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      final int calls = provider.calls;
      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(provider.calls, calls);

      // Registering a rename provider for the language makes it available.
      controller.renameService = _renameService();
      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(provider.calls, calls + 1);
    });
  });

  group('session creation', () {
    test('cursor inside a provider range creates a session (reference first)',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _WordProvider provider = _register(controller);

      await _moveTo(controller, 1, 2);

      expect(controller.linkedEditingInputVisible, isTrue);
      expect(_ranges(controller), <Range>[
        Range(1, 2, 1, 5),
        Range(1, 8, 1, 11),
      ]);
      expect(controller.linkedEditing.referenceRange, Range(1, 2, 1, 5));
      expect(provider.lastPosition, const Position(1, 2));
      // No provider wordPattern -> the language configuration's word regex is
      // compiled and used.
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-zA-Z]+');
    });

    test('cursor at the end edge of a range still targets that range', () async {
      final s = await _session(
        line: 1,
        column: 5,
      );
      final MonacoEditorController controller = s.controller;
      addTearDown(controller.dispose);

      expect(_ranges(controller), <Range>[
        Range(1, 2, 1, 5),
        Range(1, 8, 1, 11),
      ]);
      expect(controller.linkedEditing.referenceRange, Range(1, 2, 1, 5));
    });

    test('cursor inside a non-first range reorders it to reference', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 8);

      expect(_ranges(controller), <Range>[
        Range(1, 8, 1, 11),
        Range(1, 2, 1, 5),
      ]);
      expect(controller.linkedEditing.referenceRange, Range(1, 8, 1, 11));
    });

    test('renameOnType also enables linked editing', () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
        renameOnType: true,
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(_ranges(controller), hasLength(2));
    });

    test('disabled options leave the session off', () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
        renameOnType: false,
      );
      addTearDown(controller.dispose);
      final _WordProvider provider = _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
      expect(provider.calls, 0);
    });

    test('ranges that do not contain the cursor do not create a session',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      _register(
        controller,
        rangesOverride: <Range>[Range(1, 8, 1, 11)],
      );
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
    });

    test('null, empty and throwing providers do not create a session',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: _WordProvider(throwError: true),
        priority: 30,
      );
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: _WordProvider(rangesOverride: const <Range>[]),
        priority: 20,
      );
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: _NullProvider(),
        priority: 10,
      );
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
    });

    test('a lower-priority provider is used when the first one throws',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      _register(controller, throwError: true, priority: 20);
      final _WordProvider fallback = _register(controller, priority: 1);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(fallback.calls, 1);
    });

    test('read-only controllers never start a session', () async {
      final MonacoEditorController controller = _controller(
        readOnly: true,
        linkedEditing: true,
      );
      addTearDown(controller.dispose);
      final _WordProvider provider = _register(controller);

      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(provider.calls, 0);

      expect(controller.executeCommand('editor.action.linkedEditing'), isFalse);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
    });

    test('turning the option off ends the session; turning it on re-queries',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);

      controller.options = controller.options.copyWith(
        extraOptions: <String, Object?>{'linkedEditing': false},
      );
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);

      controller.options = controller.options.copyWith(
        extraOptions: <String, Object?>{'linkedEditing': true},
      );
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(_ranges(controller), hasLength(2));
    });

    test('read-only option change ends an active session', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);

      controller.options = controller.options.copyWith(readOnly: true);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
    });

    test('language switch ends the session and re-queries the new language',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);

      controller.languageId = 'otherLanguage';
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);

      controller.languageId = _lang;
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(_ranges(controller), hasLength(2));
    });

    test('swapping the linked-editing service clears and re-queries', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(_ranges(controller), hasLength(2));

      // A fresh service has no providers: the old session must disappear.
      controller.attachLinkedEditingRangeService(LinkedEditingRangeService());
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);

      // Attaching a service with a provider re-queries at the current cursor
      // and restores the session without moving the caret.
      final LinkedEditingRangeService replacement =
          LinkedEditingRangeService();
      final _WordProvider provider = _register(controller, service: replacement);
      controller.attachLinkedEditingRangeService(replacement);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(provider.calls, 1);
      expect(_ranges(controller), hasLength(2));
    });

    test('dispose removes tracked decorations from an external model', () async {
      final Document model = Document.create(_state);
      final MonacoEditorController external = MonacoEditorController(
        model: model,
        languageId: _lang,
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{'linkedEditing': true},
        ),
        languageConfigurations: _configs(),
      );
      _register(external);
      external.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await external.linkedEditing.settled;
      expect(_ranges(external), hasLength(2));

      external.dispose();
      // Decorations are gone from the still-alive model: a new controller sees
      // the same clean document.
      expect(
        model.getDecorationsInRange(
          Range(1, 1, 1, model.getLineMaxColumn(1)),
        ),
        isEmpty,
      );
      model.dispose();
    });
  });

  group('provider registry changes', () {
    test('registering a provider at runtime starts a session', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);

      final _WordProvider provider = _register(controller);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(_ranges(controller), hasLength(2));
      expect(provider.calls, 1);
    });

    test('replacing the provider refreshes an active session', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;
      expect(_ranges(controller), hasLength(2));

      final _WordProvider replacement = _WordProvider(
        rangesOverride: <Range>[Range(1, 1, 1, 4), Range(1, 6, 1, 9)],
      );
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: replacement,
        priority: 20,
      );
      await controller.linkedEditing.settled;
      expect(_ranges(controller), <Range>[
        Range(1, 1, 1, 4),
        Range(1, 6, 1, 9),
      ]);
      expect(replacement.calls, 1);
    });

    test('disposing the provider clears an active session', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _WordProvider provider = _WordProvider();
      final MonacoDisposable dispose = controller.linkedEditingRangeService
          .registry
          .register(
            selector: const LanguageSelector.language(_lang),
            provider: provider,
          );
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);

      dispose();
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
    });

    test('a registry change re-subscribes after swapping the service',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);

      final LinkedEditingRangeService replacement = LinkedEditingRangeService();
      controller.attachLinkedEditingRangeService(replacement);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);

      final _WordProvider provider = _register(controller, service: replacement);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(provider.calls, 1);
    });

    test('provider changes leave a forced one-shot highlight alone while the '
        'option is off', () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
      );
      addTearDown(controller.dispose);
      final _WordProvider provider = _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(provider.calls, 1);
      expect(_ranges(controller), hasLength(2));

      _register(controller, priority: 20);
      await controller.linkedEditing.settled;
      expect(provider.calls, 1);
      expect(_ranges(controller), hasLength(2));
      expect(controller.linkedEditingInputVisible, isTrue);
    });
  });

  group('mirror synchronization (upstream cases)', () {
    test('simple insert - initial', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iooo></iooo>');
      expect(_ranges(s.controller), <Range>[
        Range(1, 2, 1, 6),
        Range(1, 9, 1, 13),
      ]);
    });

    test('a mirror sync preserves the prev operation type '
        '(linkedEditing.ts:243-249)', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      expect(
        s.controller.getPrevEditOperationType(),
        EditOperationType.other,
      );

      // The keystroke records `TypingOther` at `cursor.ts:386`.
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iooo></iooo>');

      // Upstream saves the field, runs
      // `editor.executeEdits('linkedEditing', edits)` and restores it
      // (`linkedEditing.ts:244-249`): `Cursor.executeEdits`
      // (`cursor.ts:475-515`) never writes `prevEditOperationType` itself
      // and the `cursor.ts:255` content-listener reset — the port's
      // `_handleDocumentChanged` (`monaco_editor_controller.dart:5314-5319`)
      // — would otherwise record `Other` for the mirror batch.
      expect(
        s.controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
        reason: 'linkedEditing.ts:244-248 saves/restores the field around '
            'its executeEdits batch, so the mirror sync leaves the typing '
            'type in place',
      );
    });

    test('simple insert - middle', () async {
      final s = await _session(line: 1, column: 3);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<oioo></oioo>');
    });

    test('simple insert - end', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<oooi></oooi>');
    });

    test('simple insert end - initial', () async {
      final s = await _session(line: 1, column: 8);
      addTearDown(s.controller.dispose);
      expect(s.controller.linkedEditing.referenceRange, Range(1, 8, 1, 11));
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iooo></iooo>');
    });

    test('simple insert end - middle', () async {
      final s = await _session(line: 1, column: 9);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<oioo></oioo>');
    });

    test('simple insert end - end', () async {
      final s = await _session(line: 1, column: 11);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<oooi></oooi>');
    });

    test('simple insert - out of boundary', () async {
      final s = await _session(line: 1, column: 1);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, 'i<ooo></ooo>');
    });

    test('simple insert - out of boundary 2', () async {
      final s = await _session(line: 1, column: 6);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<ooo>i</ooo>');
    });

    test('simple insert - out of boundary 3', () async {
      final s = await _session(line: 1, column: 7);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<ooo><i/ooo>');
    });

    test('simple insert - out of boundary 4', () async {
      final s = await _session(line: 1, column: 12);
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<ooo></ooo>i');
    });

    test('continuous insert', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iiooo></iiooo>');
    });

    test('quick inserts with a range update before synchronization', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;

      // Two edits land before the mirror sync runs.
      _typeWithoutWaiting(controller, 'i');
      _typeWithoutWaiting(controller, 'j');
      await controller.linkedEditing.updateRanges();
      await controller.linkedEditing.settled;
      await _type(controller, 'k');
      expect(controller.value, '<ijkooo></ijkooo>');
    });

    test('quick inserts in the closing tag with an update before sync',
        () async {
      final s = await _session(line: 1, column: 8);
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;

      _typeWithoutWaiting(controller, 'i');
      _typeWithoutWaiting(controller, 'j');
      await controller.linkedEditing.updateRanges();
      await controller.linkedEditing.settled;
      await _type(controller, 'k');
      expect(controller.value, '<ijkooo></ijkooo>');
    });

    test('insert - move - insert', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      await _moveTo(s.controller, 1, 4);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<ioioo></ioioo>');
    });

    test('insert - move - insert outside region', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      await _moveTo(s.controller, 1, 7);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iooo>i</iooo>');
    });

    test('edits outside the reference range refresh linked editing', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;
      controller.value = '<ooo></other>';
      await controller.linkedEditing.settled;
      expect(_ranges(controller), <Range>[Range(1, 2, 1, 5)]);
      await _type(controller, 'i');
      expect(controller.value, '<iooo></other>');
    });

    test('selection insert - simple', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _select(s.controller, 1, 2, 1, 3);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<ioo></ioo>');
    });

    test('selection insert - whole', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _select(s.controller, 1, 2, 1, 5);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<i></i>');
    });

    test('selection insert - across boundary', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _select(s.controller, 1, 1, 1, 3);
      await _type(s.controller, 'i');
      expect(s.controller.value, 'ioo></oo>');
    });

    test('breakout - type space at the end of the reference', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _type(s.controller, ' ');
      expect(s.controller.value, '<ooo ></ooo>');
      // The cursor moved past the reference; the follow-up query has no word
      // there, so the session ends.
      expect(s.controller.linkedEditingInputVisible, isFalse);
    });

    test('breakout - type space at the end then undo', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _type(s.controller, ' ');
      s.controller.undo();
      await s.controller.linkedEditing.settled;
      expect(s.controller.value, '<ooo></ooo>');
    });

    test('breakout - type space in the middle', () async {
      final s = await _session(line: 1, column: 4);
      addTearDown(s.controller.dispose);
      await _type(s.controller, ' ');
      expect(s.controller.value, '<oo o></ooo>');
    });

    test('breakout - paste content starting with space', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _type(s.controller, ' i="i"');
      expect(s.controller.value, '<ooo i="i"></ooo>');
    });

    test('breakout - paste content starting with space then undo', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _type(s.controller, ' i="i"');
      s.controller.undo();
      await s.controller.linkedEditing.settled;
      expect(s.controller.value, '<ooo></ooo>');
    });

    test('breakout - paste content starting with space in the middle',
        () async {
      final s = await _session(line: 1, column: 4);
      addTearDown(s.controller.dispose);
      await _type(s.controller, ' i');
      expect(s.controller.value, '<oo io></ooo>');
    });

    test('delete - left char', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _runCommand(s.controller, 'deleteLeft');
      expect(s.controller.value, '<oo></oo>');
      expect(_ranges(s.controller), <Range>[
        Range(1, 2, 1, 4),
        Range(1, 7, 1, 9),
      ]);
    });

    test('quick deletes with a range update before synchronization', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;
      controller.executeCommand('deleteLeft');
      controller.executeCommand('deleteLeft');
      await controller.linkedEditing.updateRanges();
      await controller.linkedEditing.settled;
      await _runCommand(controller, 'deleteLeft');
      expect(controller.value, '<></>');
    });

    test('delete - left char then undo restores the whole pair', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _runCommand(s.controller, 'deleteLeft');
      expect(s.controller.value, '<oo></oo>');
      s.controller.undo();
      await s.controller.linkedEditing.settled;
      expect(s.controller.value, '<ooo></ooo>');
    });

    test('delete - left word', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _runCommand(s.controller, 'deleteWordLeft');
      expect(s.controller.value, '<></>');
    });

    test('delete - left word then undo twice', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _runCommand(s.controller, 'deleteWordLeft');
      s.controller.undo();
      s.controller.undo();
      await s.controller.linkedEditing.settled;
      expect(s.controller.value, '<ooo></ooo>');
    });

    test('delete - selection', () async {
      final s = await _session(line: 1, column: 5);
      addTearDown(s.controller.dispose);
      await _select(s.controller, 1, 2, 1, 3);
      await _runCommand(s.controller, 'deleteLeft');
      expect(s.controller.value, '<oo></oo>');
    });

    test('delete - selection across boundary', () async {
      final s = await _session(line: 1, column: 3);
      addTearDown(s.controller.dispose);
      await _select(s.controller, 1, 1, 1, 3);
      await _runCommand(s.controller, 'deleteLeft');
      expect(s.controller.value, 'oo></oo>');
    });

    test('undo/redo - simple undo', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      s.controller.undo();
      s.controller.undo();
      await s.controller.linkedEditing.settled;
      expect(s.controller.value, '<ooo></ooo>');
    });

    test('undo/redo - simple undo/redo', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      s.controller.undo();
      s.controller.redo();
      await s.controller.linkedEditing.settled;
      expect(s.controller.value, '<iooo></iooo>');
    });

    test('multiline insert', () async {
      final s = await _session(text: '<ooo>\n</ooo>');
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iooo>\n</iooo>');
    });
  });

  group('word pattern stop conditions', () {
    test('provider wordPattern - normal insert still syncs', () async {
      final s = await _session(
        responseWordPattern: RegExp(r'[a-yA-Y]+'),
      );
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iooo></iooo>');
    });

    test('provider wordPattern - stop char breaks out', () async {
      final s = await _session(
        responseWordPattern: RegExp(r'[a-yA-Y]+'),
      );
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'z');
      expect(s.controller.value, '<zooo></ooo>');
      // The remaining "zooo" is still a word; the follow-up query restarts a
      // single-range session around the cursor.
      expect(_ranges(s.controller), <Range>[Range(1, 2, 1, 6)]);
    });

    test('provider wordPattern - multi-char paste containing a stop char',
        () async {
      final s = await _session(
        responseWordPattern: RegExp(r'[a-yA-Y]+'),
      );
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'zo');
      expect(s.controller.value, '<zoooo></ooo>');
    });

    test('provider wordPattern - stop char at the end of the reference',
        () async {
      final s = await _session(
        line: 1,
        column: 5,
        responseWordPattern: RegExp(r'[a-yA-Y]+'),
      );
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'z');
      expect(s.controller.value, '<oooz></ooo>');
    });

    test('provider wordPattern - pattern without the inserted letter breaks',
        () async {
      final s = await _session(
        responseWordPattern: RegExp(r'[a-eA-E]+'),
      );
      addTearDown(s.controller.dispose);
      await _type(s.controller, 'i');
      expect(s.controller.value, '<iooo></ooo>');
    });

    test('language word pattern applies when the provider returns none',
        () async {
      final s = await _session(languageWordPattern: r'[a-z]+');
      addTearDown(s.controller.dispose);
      expect(s.controller.linkedEditing.wordPattern?.pattern, r'[a-z]+');
      await _type(s.controller, 'I');
      expect(s.controller.value, '<Iooo></ooo>');
    });

    test('JS-style regex source passed through LinkedEditingRanges.fromSource',
        () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: true,
        languageConfigurations: _configs(wordPattern: r'[a-z]+'),
      );
      addTearDown(controller.dispose);
      // A provider that returns a JS literal `/^[a-z]+$/i` as its word regex.
      final _WordProvider provider = _register(
        controller,
        wordPatternSource: r'/^[a-z]+$/i',
      );
      await _moveTo(controller, 1, 2);
      expect(provider.calls, 1);
      // Case-insensitive pattern: an upper-case letter is accepted, and the
      // compiler unwraps the JS literal.
      await _type(controller, 'I');
      expect(controller.value, '<Iooo></Iooo>');
    });
  });

  group('cancellation and session lifecycle', () {
    test('Escape/cancelLinkedEditingInput clears an active session', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;
      expect(controller.linkedEditingInputVisible, isTrue);

      expect(controller.executeCommand('cancelLinkedEditingInput'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
      // Cancelling is not an edit: the text and provider calls are untouched.
      expect(controller.value, _state);
      expect(s.provider.calls, 1);
    });

    test('moving the cursor out of the ranges ends the session', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;
      await _moveTo(controller, 1, 6);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
    });

    test('moving into a mirror range makes it the new reference', () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;
      await _moveTo(controller, 1, 9);
      expect(_ranges(controller), <Range>[
        Range(1, 8, 1, 11),
        Range(1, 2, 1, 5),
      ]);
      await _type(controller, 'i');
      expect(controller.value, '<oioo></oioo>');
    });

    test('multi-cursor selection clears the session and blocks syncing',
        () async {
      final s = await _session();
      addTearDown(s.controller.dispose);
      final MonacoEditorController controller = s.controller;
      expect(controller.linkedEditingInputVisible, isTrue);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(1, 9)),
      ]);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
    });

    test('command start with the option disabled highlights once and installs '
        'no listeners (upstream forced path)', () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
      );
      addTearDown(controller.dispose);
      final _WordProvider provider = _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(provider.calls, 0);

      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(controller.linkedEditing.isForced, isTrue);
      expect(_ranges(controller), hasLength(2));
      final int callsAfterStart = provider.calls;

      // Upstream only installs cursor/content listeners when the feature is
      // enabled. Typing therefore changes only the reference text: no mirror
      // edit and no follow-up query.
      await _type(controller, 'i');
      expect(controller.value, '<iooo></ooo>');
      expect(_ranges(controller), <Range>[
        Range(1, 2, 1, 6),
        // The mirror shifted right because the edit happened before it; no
        // mirror edit was applied.
        Range(1, 9, 1, 12),
      ]);
      expect(provider.calls, callsAfterStart);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(controller.linkedEditing.isForced, isTrue);

      // Moving the cursor neither ends nor re-queries the one-shot highlight.
      await _moveTo(controller, 1, 7);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(provider.calls, callsAfterStart);
      expect(_ranges(controller), hasLength(2));

      // Escape / `cancelLinkedEditingInput` is still the way out.
      expect(controller.executeCommand('cancelLinkedEditingInput'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(controller.linkedEditing.isForced, isFalse);
      expect(_ranges(controller), isEmpty);
    });

    test('the forced command can be re-run to refresh the one-shot highlight',
        () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
      );
      addTearDown(controller.dispose);
      final _WordProvider provider = _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(provider.calls, 1);
      expect(_ranges(controller), hasLength(2));

      // Move to the mirror range and invoke the command again: the query runs
      // again and reorders that range to be the reference.
      await _moveTo(controller, 1, 9);
      expect(_ranges(controller), <Range>[
        Range(1, 2, 1, 5),
        Range(1, 8, 1, 11),
      ]);
      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(provider.calls, 2);
      expect(_ranges(controller), <Range>[
        Range(1, 8, 1, 11),
        Range(1, 2, 1, 5),
      ]);
    });

    test('cancel drops an in-flight provider result', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _PendingProvider provider = _PendingProvider();
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      // Let the initial request start.
      await Future<void>.microtask(() {});
      expect(provider.completers, hasLength(1));

      // Cancel before the provider answers.
      controller.executeCommand('cancelLinkedEditingInput');
      expect(provider.tokens.first.isCancelled, isTrue);
      provider.completers.first.complete(
        LinkedEditingRanges(
          ranges: <Range>[Range(1, 2, 1, 5), Range(1, 8, 1, 11)],
        ),
      );
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(controller), isEmpty);
    });

    test('a stale provider result is ignored when the cursor moved on',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _PendingProvider provider = _PendingProvider();
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await Future<void>.microtask(() {});
      expect(provider.completers, hasLength(1));

      // Move outside while request #1 is pending; request #2 starts.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      expect(provider.completers.length, greaterThanOrEqualTo(2));

      // Answer the stale request with ranges that would have covered the old
      // cursor; it must not create a session at the new position.
      provider.completers.first.complete(
        LinkedEditingRanges(
          ranges: <Range>[Range(1, 2, 1, 5), Range(1, 8, 1, 11)],
        ),
      );
      await Future<void>.microtask(() {});
      expect(controller.linkedEditingInputVisible, isFalse);

      // The current request can still answer.
      provider.completers.last.complete(null);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isFalse);
    });

    test('provider request is cancelled when the cursor leaves mid-flight',
        () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _PendingProvider provider = _PendingProvider();
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await Future<void>.microtask(() {});
      expect(provider.tokens, hasLength(1));

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      expect(provider.tokens.first.isCancelled, isTrue);
    });

    test('widget-style controller swap semantics: disposing the widget clears '
        'a host-owned session', () async {
      // This mirrors SemiCodeEditor.dispose -> stopLinkedEditing; the widget
      // test covers the full flow. Here we assert the controller API itself.
      final s = await _session();
      addTearDown(s.controller.dispose);
      s.controller.stopLinkedEditing();
      expect(s.controller.linkedEditingInputVisible, isFalse);
      expect(_ranges(s.controller), isEmpty);
    });
  });

  group('language word pattern cache (linkedEditing.ts:140-144, 335)', () {
    test('a configuration change refreshes the cached language pattern but '
        'not the active session pattern until the next provider result',
        () async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              _lang,
              const LanguageConfiguration(wordPattern: r'[a-zA-Z]+'),
            );
      final MonacoEditorController controller = _controller(
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(
        controller.linkedEditing.languageWordPattern?.pattern,
        r'[a-zA-Z]+',
      );
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-zA-Z]+');

      // The registry event reaches the model's
      // `onDidChangeLanguageConfiguration` callback synchronously
      // (`Event.runAndSubscribe`, linkedEditing.ts:140-144), which refreshes
      // only `_languageWordPattern`.
      registry.register(
        _lang,
        const LanguageConfiguration(wordPattern: r'[a-z]+'),
      );
      expect(controller.linkedEditing.languageWordPattern?.pattern, r'[a-z]+');
      // Upstream `_currentWordPattern` is not replaced by a configuration
      // change; only a provider result replaces it (`:335`).
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-zA-Z]+');

      // Typing still validates against the active session's captured pattern.
      await _type(controller, 'I');
      expect(controller.value, '<Iooo></Iooo>');
      // The content-change follow-up query takes the refreshed cache.
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-z]+');

      // Upper-case no longer survives the new language pattern.
      await _type(controller, 'I');
      expect(controller.value, '<IIooo></Iooo>');
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-z]+');
    });

    test('disposing the effective language configuration falls back to the '
        'default word definition', () async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoDisposable registration = registry.register(
        _lang,
        const LanguageConfiguration(wordPattern: r'[a-zA-Z]+'),
      );
      final MonacoEditorController controller = _controller(
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-zA-Z]+');

      // The registration disposable fires `onDidChange` (upstream `:341`); the
      // language cache refreshes to `getWordDefinition()`, which falls back to
      // `DEFAULT_WORD_REGEXP` when no configuration remains
      // (`languageConfigurationRegistry.ts:382,399`).
      registration();
      expect(
        controller.linkedEditing.languageWordPattern?.pattern,
        defaultWordPattern,
      );
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-zA-Z]+');

      // Force the next query to take the refreshed cache.
      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(
        controller.linkedEditing.wordPattern?.pattern,
        defaultWordPattern,
      );

      // The default word definition does not cover `.`, so the mirror is not
      // updated. The old "no restriction" fallback would have mirrored it.
      await _type(controller, '.');
      expect(controller.value, '<.ooo></ooo>');
    });

    test('a language configuration without wordPattern resolves to the '
        'default word definition', () async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(_lang, const LanguageConfiguration());
      final MonacoEditorController controller = _controller(
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(
        controller.linkedEditing.languageWordPattern?.pattern,
        defaultWordPattern,
      );
      expect(
        controller.linkedEditing.wordPattern?.pattern,
        defaultWordPattern,
      );
    });

    test('a configuration change for another language does not refresh the '
        'cache', () async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              _lang,
              const LanguageConfiguration(wordPattern: r'[a-zA-Z]+'),
            );
      final MonacoEditorController controller = _controller(
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(
        controller.linkedEditing.languageWordPattern?.pattern,
        r'[a-zA-Z]+',
      );

      // The controller forwards only `e.affects(languageId)` events, mirroring
      // `tokenizationTextModelPart.handleLanguageConfigurationServiceChange`.
      registry.register(
        'someOtherLanguage',
        const LanguageConfiguration(wordPattern: r'[0-9]+'),
      );
      expect(
        controller.linkedEditing.languageWordPattern?.pattern,
        r'[a-zA-Z]+',
      );
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-zA-Z]+');
    });

    test('a forced one-shot session started without enabling the option has '
        'no cached language word pattern', () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditing.languageWordPattern, isNull);

      expect(controller.executeCommand('editor.action.linkedEditing'), isTrue);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(controller.linkedEditing.isForced, isTrue);
      // Upstream installs `model.onDidChangeLanguageConfiguration` only in
      // `reinitialize`'s enabled branch (linkedEditing.ts:135-144);
      // `_languageWordPattern` stays at its constructor value `null`, so the
      // provider-less session has no language word pattern.
      expect(controller.linkedEditing.languageWordPattern, isNull);
      expect(controller.linkedEditing.wordPattern, isNull);
    });

    test('enabling the option installs the configuration subscription and '
        'fills the cache', () async {
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _moveTo(controller, 1, 2);
      expect(controller.linkedEditing.languageWordPattern, isNull);

      controller.options = controller.options.copyWith(
        extraOptions: <String, Object?>{'linkedEditing': true},
      );
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(
        controller.linkedEditing.languageWordPattern?.pattern,
        r'[a-zA-Z]+',
      );
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-zA-Z]+');

      // Now the enabled session tracks configuration changes again.
      controller.languageConfigurationRegistry.register(
        _lang,
        const LanguageConfiguration(wordPattern: r'[a-z]+'),
      );
      expect(controller.linkedEditing.languageWordPattern?.pattern, r'[a-z]+');
    });
  });
}

/// Types [text] synchronously at the primary cursor without awaiting sync;
/// used by the upstream "quick inserts" scenarios.
void _typeWithoutWaiting(MonacoEditorController controller, String text) {
  final Selection selection = controller.primarySelection;
  final String oldValue = controller.value;
  final int start = _offset(
    controller,
    selection.startLineNumber,
    selection.startColumn,
  );
  final int end = _offset(
    controller,
    selection.endLineNumber,
    selection.endColumn,
  );
  final String next =
      oldValue.substring(0, start) + text + oldValue.substring(end);
  final int caret = start + text.length;
  controller.applyTextInput(
    next,
    selectionAnchorOffset: caret,
    selectionExtentOffset: caret,
  );
}
