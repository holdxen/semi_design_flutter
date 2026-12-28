// Upstream-derived unit tests for list-level `InlineCompletions.suppressSuggestions`,
// the `inlineSuggestionSuppressSuggestions` context key and the suggest-widget
// gates (`MON-F-32` wave169).
//
// Upstream sources (VS Code `bfbf12b35b9`, 1.148.0):
//   * `src/vs/editor/common/languages.ts:928-941` — `InlineCompletions` declares
//     `readonly suppressSuggestions?: boolean | undefined` at `:935` (grep of
//     `suppressSuggestions` in `languages.ts` matches ONLY `:935`, not item
//     `InlineCompletion`).
//   * `src/vs/monaco.d.ts` — `IInlineSuggestOptions` (`:4823`) holds the editor
//     option `suppressSuggestions` at `:4838`; `InlineCompletions` (`:7718`)
//     holds list `suppressSuggestions` at `:7724`; `InlineCompletion` (`:7640`)
//     has none.
//   * `src/vs/editor/contrib/inlineCompletions/browser/controller/inlineCompletionContextKeys.ts:12,16`:
//     `inlineSuggestionVisible` (`RawContextKey<boolean>` default `false`) and
//     `suppressSuggestions` (`'inlineSuggestionSuppressSuggestions'`,
//     `RawContextKey<boolean | undefined>` default `undefined` → Dart `null`).
//   * `src/vs/editor/contrib/inlineCompletions/browser/controller/inlineCompletionsController.ts:388-392,399-403`:
//     context key bindings for `suppressSuggestions` and `inlineSuggestionVisible`.
//   * `src/vs/editor/contrib/suggest/browser/suggestModel.ts:110-120,122-132`:
//     `canShowQuickSuggest` and `canShowSuggestOnTriggerCharacters` (identical
//     bodies, called at `:439` and `:250`).
//   * `src/vs/workbench/api/common/extHostLanguageFeatures.ts:1486-1553`:
//     extension-facing `vscode.InlineCompletions` (`vscode.d.ts` has no
//     `suppressSuggestions`) is normalized to `suppressSuggestions: false`
//     on the extHost protocol object at `:1553`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _StaticInlineProvider implements InlineCompletionProvider {
  _StaticInlineProvider(this.list);
  final InlineCompletionList? list;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => list;
}

void main() {
  group(
    'InlineCompletionContextKeys (inlineCompletionContextKeys.ts:12,16)',
    () {
      test('key names and default (null = undefined) match upstream', () {
        expect(
          InlineCompletionContextKeys.inlineSuggestionVisible,
          'inlineSuggestionVisible',
        );
        expect(
          InlineCompletionContextKeys.suppressSuggestions,
          'inlineSuggestionSuppressSuggestions',
        );
      });
    },
  );

  group('InlineCompletionList.suppressSuggestions (languages.ts:935)', () {
    final MonacoInlineCompletion itemA = MonacoInlineCompletion(
      insertText: 'alpha',
      filterText: 'alpha',
      range: Range(1, 1, 1, 2),
    );
    final MonacoInlineCompletion itemB = MonacoInlineCompletion(
      insertText: 'beta',
    );
    final InlineCompletionCommand command = InlineCompletionCommand(
      id: 'inline.explain',
      title: 'Explain',
      tooltip: 'Explain suggestion',
      arguments: <Object?>['a', 1],
      icon: 'lightbulb',
    );

    test('defaults to null (undefined); legacy item field stays bool default false', () {
      final InlineCompletionList list = InlineCompletionList(
        items: <MonacoInlineCompletion>[itemA],
      );
      expect(list.suppressSuggestions, isNull);
      expect(list.commands, isEmpty);
      // Legacy per-item field is retained untouched for source compatibility
      // and repro JSON serialization.
      expect(itemA.suppressSuggestions, isFalse);
      const MonacoInlineCompletion legacyItem = MonacoInlineCompletion(
        insertText: 'x',
        suppressSuggestions: true,
      );
      expect(legacyItem.suppressSuggestions, isTrue);
    });

    test('distinguishes true, false and omitted (null)', () {
      final InlineCompletionList yes = InlineCompletionList(
        items: <MonacoInlineCompletion>[itemA],
        suppressSuggestions: true,
      );
      final InlineCompletionList no = InlineCompletionList(
        items: <MonacoInlineCompletion>[itemA],
        suppressSuggestions: false,
      );
      final InlineCompletionList omitted = InlineCompletionList(
        items: <MonacoInlineCompletion>[itemA],
      );
      expect(yes.suppressSuggestions, isTrue);
      expect(no.suppressSuggestions, isFalse);
      expect(omitted.suppressSuggestions, isNull);
      expect(yes == no, isFalse);
      expect(
        no == omitted,
        isFalse,
        reason: 'explicit false must not equal omitted/undefined (null)',
      );
      expect(yes == omitted, isFalse);
    });

    test(
      'copyWith preserves by omission, sets false/true and clears via null',
      () {
        final InlineCompletionList list = InlineCompletionList(
          items: <MonacoInlineCompletion>[itemA, itemB],
          commands: <InlineCompletionCommand>[command],
          suppressSuggestions: true,
        );
        final InlineCompletionList kept = list.copyWith(
          items: <MonacoInlineCompletion>[itemA],
        );
        expect(kept.suppressSuggestions, isTrue);
        expect(kept.items, <MonacoInlineCompletion>[itemA]);
        expect(kept.commands, <InlineCompletionCommand>[command]);

        final InlineCompletionList setFalse = kept.copyWith(
          suppressSuggestions: false,
        );
        expect(setFalse.suppressSuggestions, isFalse);

        final InlineCompletionList cleared = setFalse.copyWith(
          suppressSuggestions: null,
        );
        expect(cleared.suppressSuggestions, isNull);
        expect(cleared.items, kept.items);

        final InlineCompletionList setTrue = cleared.copyWith(
          suppressSuggestions: true,
        );
        expect(setTrue.suppressSuggestions, isTrue);
      },
    );

    test(
      'value equality and hashCode include suppressSuggestions and commands',
      () {
        final InlineCompletionList a = InlineCompletionList(
          items: <MonacoInlineCompletion>[itemA, itemB],
          commands: <InlineCompletionCommand>[command],
          suppressSuggestions: false,
        );
        final InlineCompletionList b = InlineCompletionList(
          items: <MonacoInlineCompletion>[itemA, itemB],
          commands: <InlineCompletionCommand>[command],
          suppressSuggestions: false,
        );
        final InlineCompletionList c = a.copyWith(suppressSuggestions: true);
        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(a == c, isFalse);
        expect(a == a.copyWith(suppressSuggestions: null), isFalse);
      },
    );

    test('toJson/toMap emit suppressSuggestions only when non-null, including false', () {
      final InlineCompletionList omitted = InlineCompletionList(
        items: <MonacoInlineCompletion>[itemA],
      );
      final InlineCompletionList explicitFalse = InlineCompletionList(
        items: <MonacoInlineCompletion>[itemA],
        suppressSuggestions: false,
      );
      final InlineCompletionList explicitTrue = InlineCompletionList(
        items: <MonacoInlineCompletion>[itemA],
        suppressSuggestions: true,
      );

      expect(omitted.toJson().containsKey('suppressSuggestions'), isFalse);
      expect(omitted.toMap().containsKey('suppressSuggestions'), isFalse);
      expect(explicitFalse.toJson()['suppressSuggestions'], false);
      expect(explicitTrue.toJson()['suppressSuggestions'], true);
    });

    test(
      'fromJson round-trips list metadata and items; missing key -> null',
      () {
        for (final bool? value in <bool?>[null, true, false]) {
          const InlineCompletionCommand cmd = InlineCompletionCommand(
            id: 'c1',
            title: 'T',
            tooltip: 'tip',
            arguments: <Object?>[1, 'two'],
            icon: 'gear',
          );
          final InlineCompletionList list = InlineCompletionList(
            items: <MonacoInlineCompletion>[itemA, itemB],
            commands: const <InlineCompletionCommand>[cmd],
            suppressSuggestions: value,
          );
          final InlineCompletionList decoded = InlineCompletionList.fromJson(
            list.toJson(),
          );
          // MonacoInlineCompletion has no operator==, so compare serialized
          // fields deeply for round-trip and value equality separately above.
          expect(
            decoded.toJson(),
            list.toJson(),
            reason: 'round-trip for suppressSuggestions=$value',
          );
          expect(decoded.suppressSuggestions, value);
          expect(decoded.items.first.range, itemA.range);
          expect(decoded.items.first.filterText, 'alpha');
          expect(decoded.commands.single.arguments, <Object?>[1, 'two']);
          expect(decoded.commands.single.icon, 'gear');
        }
        final InlineCompletionList fromBare = InlineCompletionList.fromJson(
          const <String, Object?>{
            'items': <Object?>[
              <String, Object?>{'insertText': 'plain'},
            ],
          },
        );
        expect(fromBare.suppressSuggestions, isNull);
        expect(fromBare.items.single.insertText, 'plain');
      },
    );

    test('InlineCompletionService.provideCompletionsList keeps list suppressSuggestions', () async {
      for (final bool? value in <bool?>[null, false, true]) {
        final InlineCompletionService service = InlineCompletionService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _StaticInlineProvider(
            InlineCompletionList(
              items: const <MonacoInlineCompletion>[
                MonacoInlineCompletion(insertText: 'hi'),
              ],
              suppressSuggestions: value,
            ),
          ),
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a',
          languageId: 'dart',
        );
        try {
          final InlineCompletionList? result = await service
              .provideCompletionsList(
                controller: controller,
                position: const Position(1, 2),
              );
          expect(result, isNotNull);
          expect(result!.suppressSuggestions, value);
        } finally {
          controller.dispose();
        }
      }
    });
  });

  group('resolveSuppressSuggestionsContextKey (inlineCompletionsController.ts:388-392)', () {
    // (hasPrimaryGhostText, hasInlineSuggestion, listSuppressSuggestions) -> expected
    final List<({bool ghost, bool suggestion, bool? list, bool? expected})>
    cases = <({bool ghost, bool suggestion, bool? list, bool? expected})>[
      (ghost: false, suggestion: false, list: null, expected: null),
      (ghost: false, suggestion: false, list: true, expected: null),
      (ghost: false, suggestion: false, list: false, expected: null),
      (ghost: false, suggestion: true, list: null, expected: null),
      (ghost: false, suggestion: true, list: true, expected: null),
      (ghost: false, suggestion: true, list: false, expected: null),
      (ghost: true, suggestion: false, list: null, expected: null),
      (ghost: true, suggestion: false, list: true, expected: null),
      (ghost: true, suggestion: false, list: false, expected: null),
      // Only state?.primaryGhostText && state?.inlineSuggestion truthy reads
      // the list property — and that property itself can still be undefined.
      (ghost: true, suggestion: true, list: null, expected: null),
      (ghost: true, suggestion: true, list: true, expected: true),
      (ghost: true, suggestion: true, list: false, expected: false),
    ];
    for (final ({bool ghost, bool suggestion, bool? list, bool? expected}) c
        in cases) {
      test(
        'ghost=${c.ghost}, suggestion=${c.suggestion}, list=${c.list} -> ${c.expected}',
        () {
          expect(
            InlineSuggestionSuggestGate.resolveSuppressSuggestionsContextKey(
              hasPrimaryGhostText: c.ghost,
              hasInlineSuggestion: c.suggestion,
              listSuppressSuggestions: c.list,
            ),
            c.expected,
          );
        },
      );
    }
  });

  // Hand-derived from suggestModel.ts:110-120 (and identical :122-132):
  //   1. if (!inlineSuggestionVisible) return true;
  //   2. if (contextKeySuppressSuggestions !== undefined) return !contextKeySuppressSuggestions;
  //   3. return !optionSuppressSuggestions;
  // 2 (visible) × 3 (contextKey null/true/false) × 2 (option false/true) = 12 rows.
  final List<({bool visible, bool? ctx, bool option, bool expected})>
  truthTable12 = <({bool visible, bool? ctx, bool option, bool expected})>[
    // inlineSuggestionVisible == false: always allowed regardless of context
    // key and editor option (suggestModel.ts:111-114,123-126).
    (visible: false, ctx: null, option: false, expected: true),
    (visible: false, ctx: null, option: true, expected: true),
    (visible: false, ctx: true, option: false, expected: true),
    (visible: false, ctx: true, option: true, expected: true),
    (visible: false, ctx: false, option: false, expected: true),
    (visible: false, ctx: false, option: true, expected: true),
    // inlineSuggestionVisible == true, context key undefined/null: editor
    // option decides (suggestModel.ts:119,131).
    (visible: true, ctx: null, option: false, expected: true),
    (visible: true, ctx: null, option: true, expected: false),
    // inlineSuggestionVisible == true, context key == true: suppressed even
    // when editor option is false (suggestModel.ts:116-118,128-130).
    (visible: true, ctx: true, option: false, expected: false),
    (visible: true, ctx: true, option: true, expected: false),
    // inlineSuggestionVisible == true, context key == false: explicit false
    // overrides editor option `suppressSuggestions: true`!
    (visible: true, ctx: false, option: false, expected: true),
    (visible: true, ctx: false, option: true, expected: true),
  ];

  group('canShowQuickSuggest (suggestModel.ts:110-120)', () {
    for (final ({bool visible, bool? ctx, bool option, bool expected}) c
        in truthTable12) {
      test(
        'visible=${c.visible}, contextKey=${c.ctx}, option=${c.option} -> canShow=${c.expected}',
        () {
          expect(
            InlineSuggestionSuggestGate.canShowQuickSuggest(
              inlineSuggestionVisible: c.visible,
              contextKeySuppressSuggestions: c.ctx,
              optionSuppressSuggestions: c.option,
            ),
            c.expected,
          );
        },
      );
    }
  });

  group('canShowSuggestOnTriggerCharacters (suggestModel.ts:122-132)', () {
    for (final ({bool visible, bool? ctx, bool option, bool expected}) c
        in truthTable12) {
      test(
        'visible=${c.visible}, contextKey=${c.ctx}, option=${c.option} -> canShow=${c.expected}',
        () {
          expect(
            InlineSuggestionSuggestGate.canShowSuggestOnTriggerCharacters(
              inlineSuggestionVisible: c.visible,
              contextKeySuppressSuggestions: c.ctx,
              optionSuppressSuggestions: c.option,
            ),
            c.expected,
          );
        },
      );
    }
  });
}
