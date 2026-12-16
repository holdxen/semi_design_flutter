// Widget-level behavior for `contrib/linkedEditing` (MON-F-38).
//
// The editable editor renders the session through the content-decoration layer
// (`EditorDecorationKind.linkedEditing`), typing through the controller updates
// the mirror ranges, and the default chords (`CtrlCmd+Shift+F2` to start,
// `Escape` to cancel) are dispatched with the `LinkedEditingInputVisible`
// context key. The session is a view contribution upstream, so disposing the
// widget or switching its controller ends a session on a host-owned controller.
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart'
    show WordAtPosition, getWordAtPosition;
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

const String _lang = 'linkedEditingWidgetLang';

class _WordProvider implements LinkedEditingRangeProvider {
  int calls = 0;

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    final WordAtPosition? word = getWordAtPosition(
      model,
      position,
      wordPattern: r'[a-zA-Z]+',
    );
    if (word == null) return const LinkedEditingRanges(ranges: <Range>[]);
    final List<FindMatch> matches = TextModelSearch.findMatches(
      model,
      SearchParams(word.word, false, true, usualWordSeparators),
      model.getFullModelRange(),
      false,
      999,
    );
    return LinkedEditingRanges(
      ranges: <Range>[for (final FindMatch match in matches) match.range],
    );
  }
}

/// Rename provider backing the upstream `hasRenameProvider` precondition; the
/// linked-editing action is unavailable without one.
class _NoopRenameProvider implements RenameProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => null;
}

RenameService _renameService() {
  final RenameService service = RenameService();
  service.registry.register(
    selector: const LanguageSelector.language(_lang),
    provider: _NoopRenameProvider(),
  );
  return service;
}

LanguageConfigurationRegistry _configs() => LanguageConfigurationRegistry()
  ..register(
    _lang,
    const LanguageConfiguration(wordPattern: r'[a-zA-Z]+'),
  );

MonacoEditorController _controller({
  String text = '<ooo></ooo>',
  bool linkedEditing = true,
  bool readOnly = false,
}) => MonacoEditorController(
  text: text,
  languageId: _lang,
  options: MonacoEditorOptions(
    readOnly: readOnly,
    extraOptions: <String, Object?>{'linkedEditing': linkedEditing},
  ),
  renameService: _renameService(),
  languageConfigurations: _configs(),
);

_WordProvider _register(
  MonacoEditorController controller, {
  LinkedEditingRangeService? service,
}) {
  final _WordProvider provider = _WordProvider();
  (service ?? controller.linkedEditingRangeService).registry.register(
    selector: const LanguageSelector.language(_lang),
    provider: provider,
    priority: 10,
  );
  return provider;
}

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  MonacoEditorController? controller,
  SemiCodeTheme theme = SemiCodeTheme.vsDark,
  ValueChanged<String>? onChanged,
  LinkedEditingRangeService? linkedEditingRangeService,
}) async {
  final MonacoEditorController c = controller ?? _controller();
  final FocusNode focus = FocusNode();
  addTearDown(() {
    if (controller == null) c.dispose();
    focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 300,
          child: SemiCodeEditor(
            controller: c,
            focusNode: focus,
            theme: theme,
            onChanged: onChanged,
            linkedEditingRangeService: linkedEditingRangeService,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: c, focus: focus);
}

EditorContentDecorationsLayer? _layerOrNull(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return null;
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  return layers.isEmpty ? null : layers.single;
}

List<EditorDecoration> _linkedDecorations(WidgetTester tester) =>
    (_layerOrNull(tester)?.decorations ?? const <EditorDecoration>[])
        .where(
          (EditorDecoration d) =>
              d.kind == EditorDecorationKind.linkedEditing,
        )
        .toList();

Future<void> _moveCursor(
  WidgetTester tester,
  MonacoEditorController controller,
  int line,
  int column,
) async {
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(line, column)),
  ]);
  await controller.linkedEditing.settled;
  await tester.pump();
}

/// Types [text] at the primary cursor through the controller's platform-input
/// entry point (`applyTextInput`), then lets the mirror sync and repaint run.
Future<void> _type(
  WidgetTester tester,
  MonacoEditorController controller,
  String text,
) async {
  final Selection selection = controller.primarySelection;
  final String oldValue = controller.value;
  final int start = controller.model.getOffsetAt(
    selection.startLineNumber,
    selection.startColumn,
  );
  final int end = controller.model.getOffsetAt(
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
  await controller.linkedEditing.settled;
  await tester.pump();
}

Future<void> _sendChord(
  WidgetTester tester, {
  LogicalKeyboardKey? modifier,
  LogicalKeyboardKey? secondModifier,
  required LogicalKeyboardKey key,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (secondModifier != null) await tester.sendKeyDownEvent(secondModifier);
  await tester.sendKeyEvent(key);
  if (secondModifier != null) await tester.sendKeyUpEvent(secondModifier);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('linked editing rendering', () {
    testWidgets('paints every linked range with editor.linkedEditingBackground',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      final editor = await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);

      final List<EditorDecoration> linked = _linkedDecorations(tester);
      expect(linked, hasLength(2));
      expect(linked.map((EditorDecoration d) => d.range), <Range>[
        Range(1, 2, 1, 5),
        Range(1, 8, 1, 11),
      ]);
      expect(linked.map((EditorDecoration d) => d.color.toARGB32()), <int>[
        0x4CFF0000,
        0x4CFF0000,
      ]);
      expect(editor.focus.hasFocus, isTrue);

      // Moving the cursor out of the ranges removes the decorations.
      await _moveCursor(tester, controller, 1, 6);
      expect(_linkedDecorations(tester), isEmpty);
    });

    testWidgets('a high-contrast theme uses its linkedEditingBackground',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(
        tester,
        controller: controller,
        theme: SemiCodeTheme.hcLight,
      );
      await _moveCursor(tester, controller, 1, 2);

      final List<EditorDecoration> linked = _linkedDecorations(tester);
      expect(linked, hasLength(2));
      expect(linked.first.color.toARGB32(), 0xFFFFFFFF);
    });

    testWidgets('the primary cursor highlight follows the reference range',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      // Cursor inside the closing word: that range becomes the reference and
      // is therefore index 0.
      await _moveCursor(tester, controller, 1, 8);

      final List<EditorDecoration> linked = _linkedDecorations(tester);
      expect(linked.map((EditorDecoration d) => d.range), <Range>[
        Range(1, 8, 1, 11),
        Range(1, 2, 1, 5),
      ]);
    });

    testWidgets('typing updates the mirror and the decorated ranges',
        (WidgetTester tester) async {
      final List<String> changes = <String>[];
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(
        tester,
        controller: controller,
        onChanged: changes.add,
      );
      await _moveCursor(tester, controller, 1, 2);

      await _type(tester, controller, 'i');

      expect(controller.value, '<iooo></iooo>');
      expect(_linkedDecorations(tester).map((EditorDecoration d) => d.range), <Range>[
        Range(1, 2, 1, 6),
        Range(1, 9, 1, 13),
      ]);
      // The host observes the synchronized final text, not just the primary
      // keystroke's intermediate text.
      expect(changes, isNotEmpty);
      expect(changes.last, '<iooo></iooo>');
    });

    testWidgets('typing at the end grows the reference and updates the mirror',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 5);

      await _type(tester, controller, 'i');

      expect(controller.value, '<oooi></oooi>');
      expect(_linkedDecorations(tester).map((EditorDecoration d) => d.range), <Range>[
        Range(1, 2, 1, 6),
        Range(1, 9, 1, 13),
      ]);
    });

    testWidgets('a host-supplied linkedEditingRangeService is attached',
        (WidgetTester tester) async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final MonacoEditorController controller = _controller();
      // Register the provider on the widget-supplied service instead of the
      // controller's default one.
      final _WordProvider hostProvider = _WordProvider();
      service.registry.register(
        selector: const LanguageSelector.language(_lang),
        provider: hostProvider,
      );
      await _pumpEditor(
        tester,
        controller: controller,
        linkedEditingRangeService: service,
      );
      await _moveCursor(tester, controller, 1, 2);

      // One query from attaching the service at the initial cursor and one
      // after moving into a word.
      expect(hostProvider.calls, greaterThanOrEqualTo(1));
      expect(_linkedDecorations(tester), hasLength(2));
    });

    testWidgets('a provider registered at runtime repaints the ranges',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_linkedDecorations(tester), isEmpty);

      _register(controller);
      await controller.linkedEditing.settled;
      await tester.pump();

      expect(controller.linkedEditingInputVisible, isTrue);
      expect(_linkedDecorations(tester), hasLength(2));
    });
  });

  group('keyboard dispatch', () {
    testWidgets('Escape cancels the session and removes the decorations',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);
      expect(_linkedDecorations(tester), hasLength(2));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(controller.linkedEditingInputVisible, isFalse);
      expect(controller.value, '<ooo></ooo>');
      expect(_linkedDecorations(tester), isEmpty);
    });

    testWidgets('Shift+Escape also cancels the session',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.shiftLeft,
        key: LogicalKeyboardKey.escape,
      );

      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_linkedDecorations(tester), isEmpty);
    });

    testWidgets('Escape without a session leaves selection/typing untouched',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      controller.setSelections(<Selection>[
        Selection(1, 2, 1, 4),
      ]);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // The core cancelSelection rule still applies when linked editing is not
      // visible (upstream Escape weight only wins while the context is set):
      // the text is untouched and no linked session appears.
      expect(controller.value, '<ooo></ooo>');
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_linkedDecorations(tester), isEmpty);
    });

    testWidgets(
        'CtrlCmd+Shift+F2 starts linked editing even when the option is off',
        (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = _controller(
        linkedEditing: false,
      );
      final _WordProvider provider = _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(provider.calls, 0);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        secondModifier: LogicalKeyboardKey.shiftLeft,
        key: LogicalKeyboardKey.f2,
      );
      await controller.linkedEditing.settled;
      await tester.pump();

      expect(controller.linkedEditingInputVisible, isTrue);
      expect(provider.calls, greaterThanOrEqualTo(1));
      expect(_linkedDecorations(tester), hasLength(2));
      final int callsAfterStart = provider.calls;

      // Upstream's forced path installs no listeners while the option is off:
      // typing changes only the reference text (no mirror sync, no re-query).
      await _type(tester, controller, 'i');
      expect(controller.value, '<iooo></ooo>');
      expect(provider.calls, callsAfterStart);
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(_linkedDecorations(tester), hasLength(2));

      // Escape still cancels the one-shot highlight.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_linkedDecorations(tester), isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('F2+Shift+Ctrl does not start linked editing on a read-only '
        'editor', (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = _controller(readOnly: true);
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        secondModifier: LogicalKeyboardKey.shiftLeft,
        key: LogicalKeyboardKey.f2,
      );
      await controller.linkedEditing.settled;
      await tester.pump();

      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_linkedDecorations(tester), isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
        'CtrlCmd+Shift+F2 does not start linked editing without a rename '
        'provider (upstream hasRenameProvider precondition)',
        (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = MonacoEditorController(
        text: '<ooo></ooo>',
        languageId: _lang,
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{'linkedEditing': false},
        ),
        languageConfigurations: _configs(),
      );
      addTearDown(controller.dispose);
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);
      expect(controller.hasRenameProvider, isFalse);
      expect(controller.linkedEditingInputVisible, isFalse);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        secondModifier: LogicalKeyboardKey.shiftLeft,
        key: LogicalKeyboardKey.f2,
      );
      await controller.linkedEditing.settled;
      await tester.pump();

      expect(controller.linkedEditingInputVisible, isFalse);
      expect(_linkedDecorations(tester), isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('lifecycle', () {
    testWidgets('disposing the widget clears a host-owned controller session',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);
      expect(_linkedDecorations(tester), hasLength(2));

      // Unmount the editor; the external controller stays alive.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(controller.linkedEditingInputVisible, isFalse);
      expect(controller.linkedEditingRanges, isEmpty);
    });

    testWidgets('switching the controller ends the previous session',
        (WidgetTester tester) async {
      final MonacoEditorController first = _controller();
      final MonacoEditorController second = _controller();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      _register(first);
      _register(second);

      await _pumpEditor(tester, controller: first);
      await _moveCursor(tester, first, 1, 2);
      expect(first.linkedEditingInputVisible, isTrue);

      await _pumpEditor(tester, controller: second);
      await _moveCursor(tester, second, 1, 2);

      // The detached controller's view contribution was disposed, so its
      // session is gone; the new controller shows its own session.
      expect(first.linkedEditingInputVisible, isFalse);
      expect(second.linkedEditingInputVisible, isTrue);
      expect(_linkedDecorations(tester), hasLength(2));
    });

    testWidgets('turning the option off clears the rendered decorations',
        (WidgetTester tester) async {
      final MonacoEditorController controller = _controller();
      _register(controller);
      await _pumpEditor(tester, controller: controller);
      await _moveCursor(tester, controller, 1, 2);
      expect(_linkedDecorations(tester), hasLength(2));

      controller.options = controller.options.copyWith(
        extraOptions: const <String, Object?>{'linkedEditing': false},
      );
      await controller.linkedEditing.settled;
      await tester.pump();

      expect(_linkedDecorations(tester), isEmpty);
    });
  });
}
