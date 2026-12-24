// Upstream-derived tests for the built-in snippet variable resolution of the
// controller's real insertion paths (wave126, MON-F-54).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetVariables.ts:79-159`
//     `SelectionBasedVariableResolver`: `SELECTION`/`TM_SELECTED_TEXT`,
//     `TM_CURRENT_LINE`, `TM_CURRENT_WORD`, `TM_LINE_INDEX`, `TM_LINE_NUMBER`,
//     `CURSOR_INDEX`, `CURSOR_NUMBER` from the selection's active end and the
//     caller-supplied selection index;
//   * `snippetVariables.ts:161-210` `ModelBasedVariableResolver`:
//     `TM_FILENAME`, `TM_FILENAME_BASE` from `model.uri.fsPath`;
//   * `snippetController2.ts:132-228` `_doInsert` -> `SnippetSession.insert` /
//     `SnippetSession.merge` -> `createEditsAndSnippetsFromSelections`
//     (`snippetSession.ts:505-583,728-765`): one composite resolver per
//     selection with its caller-supplied `idx` and the selection count;
//   * `snippetSession.ts:589-680` `createEditsAndSnippetsFromEdits`: one
//     resolver per edit with the caller-supplied edit order;
//   * `snippetVariables.test.ts:67-159` ("editor variables, basics",
//     "editor variables, selection") and `snippetSession.test.ts:818-964`
//     (per-edit / per-selection `$CURSOR_INDEX`, `$TM_LINE_NUMBER`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _MapResolver implements SnippetVariableResolver {
  const _MapResolver(this.values);

  final Map<String, String> values;

  @override
  String? resolve(String name) => values[name];
}

void main() {
  test(
    'insertSnippet resolves built-in selection/model variables from the '
    'current selection',
    () {
      // upstream `SelectionBasedVariableResolver` / `ModelBasedVariableResolver`:
      // the caret at (2,6) is at the inclusive end of the word `bar`; the
      // selection is collapsed so `$TM_SELECTED_TEXT`/`$SELECTION` are
      // undefined (empty), and the document name feeds `$TM_FILENAME*`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\n  bar baz',
        documentName: 'lib/main.dart',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 6)),
      ]);

      controller.insertSnippet(
        r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/$TM_LINE_INDEX|'
        r'$TM_CURRENT_LINE|$TM_CURRENT_WORD|$TM_SELECTED_TEXT|$SELECTION|'
        r'$TM_FILENAME|$TM_FILENAME_BASE',
      );

      expect(
        controller.value,
        'foo\n  bar0/1/2/1|  bar baz|bar|||main.dart|main baz',
      );
    },
  );

  test(
    'insertSnippet resolves selection variables with the active end of a '
    'reversed selection',
    () {
      // upstream `SelectionBasedVariableResolver`: `$TM_SELECTED_TEXT` uses
      // the whole (normalized) selection; `$TM_LINE_NUMBER`/`$TM_CURRENT_WORD`
      // use `selection.positionLineNumber` (the active end). Reversed
      // selection anchor (1,8), active end (1,5) over `bar`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 8, 1, 5)]);

      controller.insertSnippet(r'[$TM_SELECTED_TEXT|$SELECTION|$TM_LINE_NUMBER]');

      expect(controller.value, 'foo [bar|bar|1]');
    },
  );

  test(
    'insertSnippet gives explicit variables priority over the built-in '
    'resolver and a host resolver fallback',
    () {
      // Upstream `TextmateSnippet.resolveVariables` snapshot: explicit map
      // entries win; the per-context built-in resolver is consulted before
      // the shared host resolver (`SnippetSession._variableResolverFor`).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(3, 1)),
      ]);
      const _MapResolver host = _MapResolver(<String, String>{
        'CURSOR_INDEX': 'host-index',
        'TM_LINE_NUMBER': 'host-line',
        'HOST_ONLY': 'host',
      });

      controller.insertSnippet(
        r'$CURSOR_INDEX/$TM_LINE_NUMBER/$HOST_ONLY',
        variables: const <String, String>{'CURSOR_INDEX': 'map-index'},
        resolver: host,
      );

      // map-index wins over both; the built-in TM_LINE_NUMBER (3) wins over
      // the host resolver; the host resolver fills HOST_ONLY. The caret at
      // (3,1) inserts before the existing `c`.
      expect(controller.value, 'a\nb\nmap-index/3/hostc');
    },
  );

  test(
    'insertSnippet merge resolves \$CURSOR_INDEX/\$TM_LINE_NUMBER per '
    'selection and keeps caller order',
    () {
      // Upstream `merge` -> `createEditsAndSnippetsFromSelections` builds one
      // context per selection (idx = caller input order, count = selection
      // count) and copies the nested template for every selection.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      final SnippetSession first = controller.insertSnippet(
        r'${1:a}' '\n' r'${1:a}',
      );
      expect(controller.value, 'a\na');
      expect(controller.selections.length, 2);
      expect(first.modeState.inSnippetMode, isTrue);

      // Swap the cursor order so the primary cursor is on line 2 (caller
      // order 0) while line 1 is caller order 1: variables must follow the
      // caller-supplied order, not the range-sorted order.
      controller.setSelections(controller.selections.reversed.toList());
      expect(first.modeState.inSnippetMode, isTrue);

      final SnippetSession merged = controller.insertSnippet(
        r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/$TM_SELECTED_TEXT',
      );

      expect(merged, same(first));
      // Line 1 was supplied second -> index 1, line number 1, selection text
      // `a`; line 2 was supplied first -> index 0, line number 2, text `a`.
      expect(controller.value, '1/2/1/a\n0/1/2/a');
    },
  );

  test(
    'insertSnippet merge forwards explicit variables and host resolver '
    'through the per-selection factory',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession first = controller.insertSnippet(r'(${1:x})');
      const _MapResolver host = _MapResolver(<String, String>{
        'TM_LINE_NUMBER': 'host-line',
        'HOST_ONLY': 'host',
      });

      final SnippetSession merged = controller.insertSnippet(
        r'$CURSOR_INDEX/$TM_LINE_NUMBER/$HOST_ONLY',
        variables: const <String, String>{'TM_LINE_NUMBER': 'map-line'},
        resolver: host,
      );

      expect(merged, same(first));
      expect(controller.value, '(0/map-line/host)');
    },
  );

  test(
    'snippetVariableResolverFactory resolves applyEdits contexts with the '
    'caller-supplied edit order',
    () {
      // Upstream `createEditsAndSnippetsFromEdits`: the edit supplied second
      // is processed first but keeps its input index for the per-edit
      // resolver. The factory wrapper gets that context from `applyEdits`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'xx\nyy',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);

      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(
            range: Range(2, 3, 2, 3),
            template: r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER',
          ),
          SnippetEdit(
            range: Range(1, 3, 1, 3),
            template: r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER',
          ),
        ],
        resolverFactory: snippetVariableResolverFactory(),
      );

      expect(session, isNotNull);
      expect(controller.value, 'xx1/2/1\nyy0/1/2');
    },
  );

  test(
    'explicit variables override the built-in factory resolver, which sits '
    'ahead of the wrapped host resolver',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);

      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(
            range: Range(1, 2, 1, 2),
            template:
                r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/$HOST_ONLY',
          ),
        ],
        variables: const <String, String>{'CURSOR_INDEX': 'map'},
        resolverFactory: snippetVariableResolverFactory(
          hostResolver: const _MapResolver(<String, String>{
            'CURSOR_INDEX': 'host',
            'TM_LINE_NUMBER': 'host-line',
            'HOST_ONLY': 'host-only',
          }),
        ),
      );

      expect(session, isNotNull);
      // `map` overrides both resolvers; the built-in CURSOR_NUMBER (index 0
      // -> 1) and TM_LINE_NUMBER (1) beat the host resolver; HOST_ONLY comes
      // from the wrapped host resolver.
      expect(controller.value, 'amap/1/1/host-onlybc');
    },
  );

  group('fresh insertSnippet resolves variables per selection (wave150)', () {
    test(
      'two cursors on different lines resolve \$CURSOR_*, \$TM_LINE_* and '
      '\$TM_CURRENT_* per cursor',
      () {
        // Upstream `createEditsAndSnippetsFromSelections`
        // (`snippetSession.ts:505-583`) builds one
        // `CompositeSnippetVariableResolver` per selection with the
        // selection's own `SelectionBasedVariableResolver` (caller-supplied
        // `idx`, `TM_CURRENT_LINE`, `TM_CURRENT_WORD`, `TM_LINE_NUMBER`,
        // `TM_LINE_INDEX`, `CURSOR_INDEX`/`CURSOR_NUMBER`), not a shared
        // primary resolver (`snippetVariables.ts:79-159`).
        final MonacoEditorController controller = MonacoEditorController(
          text: 'alpha one\nbeta two',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)), // after `alpha`
          Selection.collapsed(const Position(2, 5)), // after `beta`
        ]);

        controller.insertSnippet(
          r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/$TM_LINE_INDEX/'
          r'$TM_CURRENT_LINE/$TM_CURRENT_WORD',
        );

        expect(
          controller.value,
          'alpha0/1/1/0/alpha one/alpha one\n'
          'beta1/2/2/1/beta two/beta two',
        );
      },
    );

    test(
      'two selections resolve \$SELECTION/\$TM_SELECTED_TEXT, '
      '\$TM_CURRENT_WORD and line variables per cursor',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar\nbaz qux',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection(1, 1, 1, 4), // selects `foo`
          Selection(2, 1, 2, 4), // selects `baz`
        ]);

        controller.insertSnippet(
          r'<$CURSOR_INDEX/$CURSOR_NUMBER:$SELECTION:$TM_SELECTED_TEXT/'
          r'$TM_LINE_NUMBER/$TM_LINE_INDEX/$TM_CURRENT_WORD>',
        );

        expect(
          controller.value,
          '<0/1:foo:foo/1/0/foo> bar\n'
          '<1/2:baz:baz/2/1/baz> qux',
        );
      },
    );

    test(
      'the per-selection context uses the caller-supplied selection order, '
      'not document order',
      () {
        // Upstream `indexedSelections` keeps the original index after sorting
        // by start position (`snippetSession.ts:532-534`), and
        // `SelectionBasedVariableResolver` reports that `idx` for
        // `CURSOR_INDEX`/`CURSOR_NUMBER`, while `TM_LINE_NUMBER` and
        // `TM_CURRENT_LINE` come from the selection itself
        // (`snippetVariables.ts:135-157`).
        final MonacoEditorController controller = MonacoEditorController(
          text: 'aa\nbb',
        );
        addTearDown(controller.dispose);
        // Primary cursor on the later line: caller order and document order
        // differ.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
          Selection.collapsed(const Position(1, 3)),
        ]);

        controller.insertSnippet(
          r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/$TM_CURRENT_LINE',
        );

        expect(controller.value, 'aa1/2/1/aa\nbb0/1/2/bb');
      },
    );

    test(
      'an undefined built-in falls back to the variable default per cursor',
      () {
        // `${name:default}` applies when the per-selection built-in resolver
        // cannot derive the value: the first cursor selects `foo` and is at
        // the word `foo`; the second caret sits between the two spaces of
        // `baz  qux`, so `$TM_CURRENT_WORD` is null and `$SELECTION` is empty.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar\nbaz  qux',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection(1, 1, 1, 4),
          Selection.collapsed(const Position(2, 5)),
        ]);

        controller.insertSnippet(
          r'[${SELECTION:empty}|${TM_CURRENT_WORD:none}|$CURSOR_NUMBER]',
        );

        expect(
          controller.value,
          '[foo|foo|1] bar\nbaz [empty|none|2] qux',
        );
      },
    );

    test(
      'explicit variables win over the built-ins, which win over the host '
      'resolver, for every cursor',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a\nbb',
          // No timezoneName: CURRENT_TIMEZONE_NAME stays unresolved by the
          // built-ins, so the shared host resolver fills it for every cursor.
          documentUri: 'file:///work/lib/main.dart',
          workspaceFolder: '/work',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 3)),
        ]);
        const _MapResolver host = _MapResolver(<String, String>{
          'CURSOR_INDEX': 'host-index',
          'TM_LINE_NUMBER': 'host-line',
          'TM_CURRENT_WORD': 'host-word',
          'HOST_ONLY': 'host',
          'CURRENT_TIMEZONE_NAME': 'Host/Zone',
        });

        controller.insertSnippet(
          r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/$TM_CURRENT_LINE/'
          r'$TM_CURRENT_WORD/$HOST_ONLY/$CURRENT_TIMEZONE_NAME',
          variables: const <String, String>{
            'CURSOR_INDEX': 'map-index',
            'HOST_ONLY': 'map-host',
          },
          resolver: host,
        );

        expect(
          controller.value,
          'amap-index/1/1/a/a/map-host/Host/Zone\n'
          'bbmap-index/2/2/bb/bb/map-host/Host/Zone',
        );
      },
    );

    test('a fresh multi-cursor insert spreads \$CLIPBOARD per cursor', () {
      // `ClipboardBasedVariableResolver(readClipboardText, idx, count, spread)`
      // is built per selection with the caller index and selection count
      // (`snippetSession.ts:567-575`); the default `multiCursorPaste` is
      // `spread`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        readClipboardText: () => 'one\ntwo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(2, 2)),
      ]);

      controller.insertSnippet(r'$CLIPBOARD');

      expect(controller.value, 'aone\nbtwo');
    });

    test('single-cursor insertSnippet keeps the order 0 of a batch of 1 '
        'context', () {
      // The single-selection path is the same factory with context
      // `index: 0, count: 1`; variables are neither duplicated nor shifted.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);

      controller.insertSnippet(
        r'$CURSOR_INDEX/$CURSOR_NUMBER/$SELECTION/$TM_LINE_NUMBER/'
        r'$TM_LINE_INDEX/$TM_CURRENT_WORD',
      );

      expect(controller.value, '0/1/foo/1/0/foo bar');
    });
  });
}
