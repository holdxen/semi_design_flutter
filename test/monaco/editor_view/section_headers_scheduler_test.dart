// The `RunOnceScheduler` timing of `SectionHeaderDetector`
// (`src/vs/editor/contrib/sectionHeaders/browser/sectionHeaders.ts` at VS Code
// `bfbf12b35b9`):
//
//   this.computeSectionHeaders = this._register(new RunOnceScheduler(() => {
//     this.findSectionHeaders();
//   }, 250));
//   this.computeSectionHeaders.schedule(0);
//
//   onDidChangeModel:          currentOccurrences = {}; options = ...;
//                              this.stop(); this.computeSectionHeaders.schedule(0);
//   onDidChangeModelLanguage:  same (`stop(); schedule(0)`)
//   languageConfigurationService.onDidChange (affects language):
//                              same (`stop(); schedule(0)`)
//   onDidChangeConfiguration:  if (this.options && !e.hasChanged(minimap)) return;
//                              this.updateDecorations([]); this.stop();
//                              this.computeSectionHeaders.schedule(0);
//   onDidChangeModelContent:   this.computeSectionHeaders.schedule();   // 250 ms
//   onDidChangeModelTokens:    if (!this.computeSectionHeaders.isScheduled())
//                                this.computeSectionHeaders.schedule(1000);
//
// `findSectionHeaders` returns early without a model, with both
// `findMarkSectionHeaders` / `findRegionSectionHeaders` off, and for
// `model.isDisposed() || model.isTooLargeForSyncing()` (50 MB,
// `textModel.ts:188,368`); `dispose()` ends with `stop()`.
//
// `RunOnceScheduler.schedule(delay = this.timeout)` cancels the previous timer
// and starts a new one (`async.ts:1226-1229`), so repeated content changes
// restart the 250 ms debounce and `stop()` + `schedule(0)` replaces any pending
// content run. The port models the scheduler with `Timer` in
// `SemiCodeEditorStateOf`'s state; the displayed `EditorMinimap.sectionHeaders`
// list is the "decorations" and only changes when a scheduled run applies its
// result. A zero-duration timer only runs once the fake clock advances, so the
// tests pump 1 ms for `schedule(0)` runs.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter!
        as MinimapPainter;

List<String> _texts(WidgetTester tester) =>
    _minimap(tester).sectionHeaders
        .map((SectionHeader header) => header.text)
        .toList();

MonacoEditorOptions _minimapOptions(Map<String, Object?> minimap) =>
    MonacoEditorOptions(extraOptions: <String, Object?>{'minimap': minimap});

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String text = '// MARK: One\n',
  String languageId = 'javascript',
  MonacoEditorOptions? options,
  Monaco? monaco,
  LanguageConfigurationRegistry? languageConfigurations,
  FocusNode? focusNode,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: options,
    languageConfigurations: languageConfigurations,
  );
  final FocusNode focus = focusNode ?? FocusNode();
  addTearDown(controller.dispose);
  if (focusNode == null) addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(controller: controller, focusNode: focus, monaco: monaco),
    ),
  );
  // Initial `schedule(0)` (`sectionHeaders.ts:96`).
  await tester.pump(const Duration(milliseconds: 1));
  return controller;
}

/// Marks every line as a `comment` token, so `MARK:` text outside a real
/// comment syntax passes `updateDecorations`' token filter.
class _CommentLineTokenizer extends TokenizationSupport {
  const _CommentLineTokenizer();

  @override
  String get languageId => 'javascript';

  @override
  String get tokenPostfix => 'js';

  @override
  TokenizerState get initialState => const _CommentLineState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: 'comment'),
      ],
      endState: state,
    );
  }
}

class _CommentLineState extends TokenizerState {
  const _CommentLineState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _CommentLineState;

  @override
  bool operator ==(Object other) => other is _CommentLineState;

  @override
  int get hashCode => (_CommentLineState).hashCode;
}

void main() {
  test('isTooLargeForSyncing compares strictly against the 50 MB limit', () {
    // `TextModel._MODEL_SYNC_LIMIT = 50 * 1024 * 1024` (`textModel.ts:188`)
    // and `_isTooLargeForSyncing = bufferTextLength > limit` (line 368).
    expect(kSectionHeaderModelSyncLimit, 50 * 1024 * 1024);
    expect(
      isSectionHeaderModelTooLargeForSyncing(kSectionHeaderModelSyncLimit),
      isFalse,
    );
    expect(
      isSectionHeaderModelTooLargeForSyncing(kSectionHeaderModelSyncLimit + 1),
      isTrue,
    );
    expect(isSectionHeaderModelTooLargeForSyncing(10, limit: 10), isFalse);
    expect(isSectionHeaderModelTooLargeForSyncing(11, limit: 10), isTrue);
  });

  testWidgets('content changes debounce at 250 ms and keep the old headers', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    final SemiCodeEditorStateOf state = _state(tester);
    expect(_texts(tester), <String>['One']);
    expect(state.minimapSectionHeadersScheduledForTest, isFalse);

    controller.value = '// MARK: One\n// MARK: Two\n';
    expect(state.minimapSectionHeadersScheduledForTest, isTrue);
    // A plain pump does not advance the fake clock: the debounce is pending
    // and the previously applied headers are still what the minimap draws.
    await tester.pump();
    expect(_texts(tester), <String>['One']);
    expect(state.minimapSectionHeadersScheduledForTest, isTrue);
    await tester.pump(const Duration(milliseconds: 249));
    expect(_texts(tester), <String>['One']);
    expect(state.minimapSectionHeadersScheduledForTest, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(state.minimapSectionHeadersScheduledForTest, isFalse);
    expect(_texts(tester), <String>['One', 'Two']);
    // `updateDecorations` hands the same list to the minimap painter.
    expect(_painter(tester).sectionHeaders, _minimap(tester).sectionHeaders);
  });

  testWidgets('a second content change restarts the 250 ms debounce', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    final SemiCodeEditorStateOf state = _state(tester);
    expect(_texts(tester), <String>['One']);

    controller.value = '// MARK: A\n';
    await tester.pump(const Duration(milliseconds: 100));
    controller.value = '// MARK: B\n';
    // 200 ms after the second edit is 300 ms after the first: a scheduler that
    // did not cancel its previous timeout would have run the first one.
    await tester.pump(const Duration(milliseconds: 200));
    expect(_texts(tester), <String>['One']);
    expect(state.minimapSectionHeadersScheduledForTest, isTrue);
    await tester.pump(const Duration(milliseconds: 49));
    expect(_texts(tester), <String>['One']);
    await tester.pump(const Duration(milliseconds: 1));
    expect(state.minimapSectionHeadersScheduledForTest, isFalse);
    expect(_texts(tester), <String>['B']);
  });

  testWidgets(
    'an unrelated option change leaves the pending 250 ms content run alone',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pumpEditor(tester);
      final SemiCodeEditorStateOf state = _state(tester);
      expect(_texts(tester), <String>['One']);

      // `onDidChangeConfiguration`: `if (this.options &&
      // !e.hasChanged(EditorOption.minimap)) return;` — not a minimap change.
      controller.options = MonacoEditorOptions(fontSize: 20);
      await tester.pump();
      expect(_texts(tester), <String>['One']);
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);

      controller.value = '// MARK: One\n// MARK: Two\n';
      await tester.pump(const Duration(milliseconds: 100));
      controller.options = MonacoEditorOptions(fontSize: 22);
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      await tester.pump(const Duration(milliseconds: 149));
      expect(
        _texts(tester),
        <String>['One'],
        reason:
            'a non-minimap change neither clears the headers nor replaces the '
            '250 ms schedule with a 0 ms run',
      );
      await tester.pump(const Duration(milliseconds: 1));
      expect(_texts(tester), <String>['One', 'Two']);
    },
  );

  testWidgets(
    'a minimap option change clears the headers and replaces a pending run',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '// #region Alpha\n',
      );
      final SemiCodeEditorStateOf state = _state(tester);
      expect(_texts(tester), <String>['Alpha']);

      // A pending 250 ms content run with new text.
      controller.value = '// #region Beta\n';
      await tester.pump(const Duration(milliseconds: 100));
      expect(_texts(tester), <String>['Alpha']);

      // `onDidChangeConfiguration` for `editor.minimap`: `updateDecorations([])`
      // clears the visible headers immediately, `stop()` cancels the pending
      // content run and `schedule(0)` starts a fresh one.
      controller.options = _minimapOptions(<String, Object?>{
        'showMarkSectionHeaders': false,
      });
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      // A frame without clock advance: the cleared list is already painted.
      await tester.pump();
      expect(
        _texts(tester),
        isEmpty,
        reason: 'updateDecorations([]) removes the old headers before the run',
      );
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      // schedule(0) fires before 250 ms would have elapsed for the content
      // change, and reads the current (new) content.
      await tester.pump(const Duration(milliseconds: 1));
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);
      expect(_texts(tester), <String>['Beta']);
    },
  );

  testWidgets('a model change clears old headers and schedules a 0 ms run', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    final SemiCodeEditorStateOf state = _state(tester);
    expect(_texts(tester), <String>['One']);

    final Document next = Document.create('// MARK: Two\n');
    addTearDown(next.dispose);
    controller.setModel(next);
    // `onDidChangeModel` -> `currentOccurrences = {}` + `stop()` +
    // `schedule(0)` (`sectionHeaders.ts:41-46`). The old headers belong to the
    // detached model, so the frame before the run already paints none.
    expect(state.minimapSectionHeadersScheduledForTest, isTrue);
    await tester.pump();
    expect(_texts(tester), isEmpty);
    expect(state.minimapSectionHeadersScheduledForTest, isTrue);
    // schedule(0), not the 250 ms content debounce the port also emits for a
    // model switch.
    await tester.pump(const Duration(milliseconds: 1));
    expect(_texts(tester), <String>['Two']);
    expect(state.minimapSectionHeadersScheduledForTest, isFalse);
  });

  testWidgets(
    'disabling editor.minimap clears the headers and re-enabling recomputes',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pumpEditor(tester);
      expect(_texts(tester), <String>['One']);

      // `onDidChangeConfiguration` -> `updateDecorations([])` + `stop()` +
      // `schedule(0)`; the scheduled run finds no options (minimap is off) and
      // leaves the decorations empty.
      controller.options = MonacoEditorOptions(minimap: false);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byType(EditorMinimap), findsNothing);

      controller.options = MonacoEditorOptions();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byType(EditorMinimap), findsOneWidget);
      expect(_texts(tester), <String>['One']);
    },
  );

  testWidgets(
    'a language change keeps the previous headers until the 0 ms run',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '// MARK: Section\n',
      );
      final SemiCodeEditorStateOf state = _state(tester);
      expect(_texts(tester), <String>['Section']);

      // `onDidChangeModelLanguage` -> `stop()` + `schedule(0)`
      // (`sectionHeaders.ts:48-53`); unlike a minimap change it does not clear
      // the decorations first.
      controller.languageId = 'plaintext';
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      await tester.pump();
      expect(_texts(tester), <String>['Section']);
      await tester.pump(const Duration(milliseconds: 1));
      expect(_minimap(tester).sectionHeaders, isEmpty);
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);

      controller.languageId = 'javascript';
      await tester.pump();
      expect(_minimap(tester).sectionHeaders, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(_texts(tester), <String>['Section']);
    },
  );

  testWidgets(
    'a replaced language configuration schedules a 0 ms run without a rebuild',
    (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          createDefaultLanguageConfigurations();
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      // The default javascript configuration declares no `foldingRules`
      // markers, so the fallback `#region` pattern finds this header.
      await _pumpEditor(
        tester,
        text: '// #region Alpha\n// chapter Intro\n',
        languageConfigurations: registry,
        focusNode: focus,
      );
      final SemiCodeEditorStateOf state = _state(tester);
      expect(_texts(tester), <String>['Alpha']);

      // `languageConfigurationService.onDidChange` (affects javascript):
      // `currentOccurrences = {}; options = createOptions(...); stop();
      // schedule(0)` (`sectionHeaders.ts:55-63`). The new configuration's
      // `foldingRules.markers.start` replaces the fallback `#region` matcher
      // with `chapter`.
      registry.register(
        'javascript',
        const LanguageConfiguration(
          comments: CommentRule(
            lineComment: '//',
            blockComment: BlockCommentConfig(start: '/*', end: '*/'),
          ),
          foldingRules: FoldingRules(
            markers: FoldingMarkers(
              start: r'^\s*//\s*#?chapter\b',
              end: r'^\s*//\s*#?endchapter\b',
            ),
          ),
        ),
      );
      // `languageConfigurationService.onDidChange` (affects javascript):
      // `currentOccurrences = {}; options = createOptions(...); stop();
      // schedule(0)` (`sectionHeaders.ts:55-63`). The mounted editor
      // subscribes to `LanguageConfigurationRegistry.onDidChange` through
      // the controller's model notification, so the run is scheduled
      // synchronously; no rebuild is needed to observe the new configuration.
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      expect(_texts(tester), <String>[
        'Alpha',
      ], reason: 'the previous headers stay until the scheduled run applies');
      await tester.pump(const Duration(milliseconds: 1));
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);
      expect(_texts(tester), <String>['Intro']);
    },
  );

  testWidgets(
    'a tokenization change schedules a 1000 ms run when nothing is pending',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      await _pumpEditor(tester, text: 'MARK: Tagged\n', monaco: monaco);
      final SemiCodeEditorStateOf state = _state(tester);
      // The built-in JavaScript tokenizer sees identifiers, not comments:
      // `updateDecorations`' token filter drops the mark header.
      expect(_minimap(tester).sectionHeaders, isEmpty);

      // `onDidChangeModelTokens`: when nothing is scheduled,
      // `computeSectionHeaders.schedule(1000)` (`sectionHeaders.ts:86-90`).
      monaco.tokenizers.register('javascript', const _CommentLineTokenizer());
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      await tester.pump();
      expect(_minimap(tester).sectionHeaders, isEmpty);
      await tester.pump(const Duration(milliseconds: 999));
      expect(_minimap(tester).sectionHeaders, isEmpty);
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);
      expect(_texts(tester), <String>['Tagged']);
    },
  );

  testWidgets(
    'a tokenization change does not reschedule a pending content run',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '// MARK: One\n',
        monaco: monaco,
      );
      final SemiCodeEditorStateOf state = _state(tester);
      expect(_texts(tester), <String>['One']);

      controller.value = 'MARK: Tagged\n';
      await tester.pump(const Duration(milliseconds: 100));
      // isScheduled() is true, so `onDidChangeModelTokens` must not replace
      // the 250 ms content run with a 1000 ms one.
      monaco.tokenizers.register('javascript', const _CommentLineTokenizer());
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      await tester.pump(const Duration(milliseconds: 149));
      expect(_texts(tester), <String>['One']);
      await tester.pump(const Duration(milliseconds: 1));
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);
      expect(_texts(tester), <String>['Tagged']);
    },
  );

  testWidgets('the too-large guard skips detection for huge models', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    final SemiCodeEditorStateOf state = _state(tester);
    expect(_texts(tester), <String>['One']);

    // Lower `TextModel._MODEL_SYNC_LIMIT` for the test instead of feeding a
    // 50 MB document through the editor.
    state.minimapSectionHeaderModelSyncLimitForTest = 5;
    controller.value = '// MARK: One\n// MARK: Two\n';
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      _minimap(tester).sectionHeaders,
      isEmpty,
      reason: 'findSectionHeaders returns early for isTooLargeForSyncing()',
    );
    expect(state.minimapSectionHeadersScheduledForTest, isFalse);

    state.minimapSectionHeaderModelSyncLimitForTest =
        kSectionHeaderModelSyncLimit;
    controller.value = '// MARK: Back\n';
    await tester.pump(const Duration(milliseconds: 250));
    expect(_texts(tester), <String>['Back']);
  });

  testWidgets('dispose cancels the pending scheduler run', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    final SemiCodeEditorStateOf state = _state(tester);
    expect(_texts(tester), <String>['One']);

    controller.value = '// MARK: Two\n';
    expect(state.minimapSectionHeadersScheduledForTest, isTrue);

    // `SectionHeaderDetector.dispose`: `stop()` + `decorations.clear()`.
    await tester.pumpWidget(const SizedBox());
    expect(state.minimapSectionHeadersScheduledForTest, isFalse);
    // The cancelled timer must not fire into the disposed state.
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
