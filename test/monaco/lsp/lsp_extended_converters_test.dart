// Pure unit tests for the extended LSP → language conversions: semantic-token
// decoding/delta edits, color values, inlay hints, linked editing, workspace
// symbols, document links, pull diagnostics and resolve re-encoding.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['namespace', 'keyword', 'property', 'number'],
  tokenModifiers: <String>['declaration', 'readonly', 'static'],
);

Map<String, Object?> _range(int sl, int sc, int el, int ec) =>
    <String, Object?>{
      'start': <String, Object?>{'line': sl, 'character': sc},
      'end': <String, Object?>{'line': el, 'character': ec},
    };

void main() {
  group('semantic tokens', () {
    test('legend is read from semanticTokensProvider with invalid entries '
        'skipped', () {
      final SemanticTokensLegend legend =
          lspSemanticTokensLegendFromCapabilities(<String, Object?>{
            'semanticTokensProvider': <String, Object?>{
              'legend': <String, Object?>{
                'tokenTypes': <Object?>['variable', 7, 'function'],
                'tokenModifiers': <Object?>['static', null],
              },
            },
          });
      expect(legend.tokenTypes, <String>['variable', 'function']);
      expect(legend.tokenModifiers, <String>['static']);

      expect(lspSemanticTokensLegendFromCapabilities(null).tokenTypes, isEmpty);
      expect(
        lspSemanticTokensLegendFromCapabilities(<String, Object?>{
          'semanticTokensProvider': true,
        }).tokenTypes,
        isEmpty,
      );
    });

    test('full data decodes relative deltas, modifiers and line resets', () {
      final LspSemanticTokensResult result = lspSemanticTokensFullFromJson(
        <String, Object?>{
          'resultId': 't1',
          'data': <int>[
            0, 0, 4, 0, 0, // line 0, char 0, namespace
            0, 5, 5, 1, 3, // line 0, char 5, keyword + declaration|readonly
            1, 2, 2, 2, 0, // line 1, char 2 (absolute), property
          ],
        },
        _legend,
      );
      expect(result.resultId, 't1');
      expect(result.isDelta, isFalse);
      expect(result.tokens, hasLength(3));
      expect(result.tokens[0].line, 0);
      expect(result.tokens[0].character, 0);
      expect(result.tokens[0].length, 4);
      expect(result.tokens[0].tokenType, 'namespace');
      expect(result.tokens[0].tokenModifiers, isEmpty);
      expect(result.tokens[1].line, 0);
      expect(result.tokens[1].character, 5);
      expect(result.tokens[1].length, 5);
      expect(result.tokens[1].tokenType, 'keyword');
      expect(result.tokens[1].tokenModifiers, <String>[
        'declaration',
        'readonly',
      ]);
      expect(result.tokens[2].line, 1);
      expect(result.tokens[2].character, 2);
      expect(result.tokens[2].tokenType, 'property');
      expect(result.rawData, hasLength(15));

      // 0-based tokens convert to the existing type without a +1 shift.
      // `SemanticTokens` is `{ resultId?: string; data: Uint32Array }`
      // (`languages.ts:2542-2545`, Monaco `editor.api.d.ts:8582-8585`), and the
      // Monaco LSP client returns both fields (`LspSemanticTokensFeature.ts`),
      // so the projection must keep `resultId` and the flat `rawData`.
      final SemanticTokens projected = result.toSemanticTokens();
      expect(projected.data, result.tokens);
      expect(projected.resultId, 't1');
      expect(projected.rawData, result.rawData);
    });

    test('unknown modifier bits are ignored and out-of-range token types are '
        'skipped while the cursor still advances', () {
      final List<SemanticToken> tokens = lspDecodeSemanticTokensData(<int>[
        0, 0, 4, 0, 1 << 9, // namespace + unknown modifier bit
        0, 5, 5, 99, 0, // unknown type: skipped, char advances to 10? no: 5
        0, 1, 1, 1, 0, // keyword at char 6
      ], _legend);
      expect(tokens, hasLength(2));
      expect(tokens[0].tokenType, 'namespace');
      expect(tokens[0].tokenModifiers, isEmpty);
      expect(tokens[1].tokenType, 'keyword');
      expect(tokens[1].character, 6);
    });

    test('malformed data and edits throw FormatException', () {
      expect(
        () => lspDecodeSemanticTokensData(<int>[0, 0, 4, 0], _legend),
        throwsFormatException,
      );
      expect(
        () => lspDecodeSemanticTokensData(<int>[-1, 0, 4, 0, 0], _legend),
        throwsFormatException,
      );
      expect(
        () => lspSemanticTokensDataFromJson(<Object?>[1, 'x']),
        throwsFormatException,
      );
      expect(
        () => lspApplySemanticTokensEdits(
          <int>[0, 0, 4, 0, 0],
          const <LspSemanticTokensEdit>[
            LspSemanticTokensEdit(start: 3, deleteCount: 5),
          ],
        ),
        throwsFormatException,
      );
      expect(
        () => lspApplySemanticTokensEdits(
          <int>[0, 0, 4, 0, 0],
          const <LspSemanticTokensEdit>[
            LspSemanticTokensEdit(start: 0, deleteCount: 0, data: <int>[1, 2]),
          ],
        ),
        throwsFormatException,
      );
    });

    test('delta edits apply to the previous array and relabel tokens', () {
      final List<int> previous = <int>[
        0,
        0,
        4,
        0,
        0,
        0,
        5,
        5,
        1,
        3,
        1,
        2,
        2,
        2,
        0,
      ];
      final LspSemanticTokensResult delta = lspSemanticTokensDeltaFromJson(
        <String, Object?>{
          'resultId': 't2',
          'edits': <Object?>[
            <String, Object?>{
              'start': 10,
              'deleteCount': 5,
              'data': <int>[1, 2, 2, 3, 0],
            },
          ],
        },
        previousData: previous,
        legend: _legend,
      );
      expect(delta.resultId, 't2');
      expect(delta.isDelta, isTrue);
      expect(delta.edits, hasLength(1));
      expect(delta.rawData, hasLength(15));
      expect(delta.tokens, hasLength(3));
      expect(delta.tokens[2].line, 1);
      expect(delta.tokens[2].character, 2);
      expect(delta.tokens[2].tokenType, 'number');
      // A delta projects as a full `SemanticTokens` carrying the new resultId
      // and the *merged* flat array (upstream applies the edits before storing
      // `{resultId, data}`; `documentSemanticTokens.ts:337-406`).
      final SemanticTokens projectedDelta = delta.toSemanticTokens();
      expect(projectedDelta.resultId, 't2');
      expect(projectedDelta.rawData, <int>[
        0,
        0,
        4,
        0,
        0,
        0,
        5,
        5,
        1,
        3,
        1,
        2,
        2,
        3,
        0,
      ]);
      expect(projectedDelta.data, delta.tokens);

      // Pure deletion.
      final List<int> deleted = lspApplySemanticTokensEdits(
        previous,
        const <LspSemanticTokensEdit>[
          LspSemanticTokensEdit(start: 10, deleteCount: 5),
        ],
      );
      expect(deleted, hasLength(10));

      // Multiple edits index the previous array (VS Code semantics), even
      // when an earlier replacement changes the array length and the edits
      // are supplied out of order.
      final List<int> multi = lspApplySemanticTokensEdits(
        previous,
        const <LspSemanticTokensEdit>[
          LspSemanticTokensEdit(
            start: 10,
            deleteCount: 5,
            data: <int>[1, 2, 2, 3, 0],
          ),
          LspSemanticTokensEdit(start: 0, deleteCount: 5),
        ],
      );
      // Keep the middle token (its delta is now relative to the new start).
      expect(multi, <int>[0, 5, 5, 1, 3, 1, 2, 2, 3, 0]);

      // Overlapping edits are rejected.
      expect(
        () =>
            lspApplySemanticTokensEdits(previous, const <LspSemanticTokensEdit>[
              LspSemanticTokensEdit(start: 0, deleteCount: 5),
              LspSemanticTokensEdit(start: 3, deleteCount: 2),
            ]),
        throwsFormatException,
      );
    });

    test('delta accepts a full result fallback and rejects empty payloads', () {
      final LspSemanticTokensResult full = lspSemanticTokensDeltaFromJson(
        <String, Object?>{
          'resultId': 't3',
          'data': <int>[0, 0, 4, 0, 0],
        },
        previousData: const <int>[],
        legend: _legend,
      );
      expect(full.isDelta, isFalse);
      expect(full.tokens.single.tokenType, 'namespace');
      expect(full.toSemanticTokens().resultId, 't3');
      expect(full.toSemanticTokens().rawData, <int>[0, 0, 4, 0, 0]);

      expect(
        () => lspSemanticTokensDeltaFromJson(
          <String, Object?>{'resultId': 't4'},
          previousData: const <int>[],
          legend: _legend,
        ),
        throwsFormatException,
      );
    });

    test('range result uses the same decoder', () {
      final LspSemanticTokensResult range = lspSemanticTokensRangeFromJson(
        <String, Object?>{
          'data': <int>[0, 0, 4, 0, 0],
        },
        _legend,
      );
      expect(range.resultId, isNull);
      expect(range.tokens.single.tokenType, 'namespace');
      final SemanticTokens projectedRange = range.toSemanticTokens();
      expect(projectedRange.resultId, isNull);
      expect(projectedRange.rawData, <int>[0, 0, 4, 0, 0]);

      // LSP `SemanticTokens` (also the range response shape) has an optional
      // `resultId`; when present it is preserved by the projection, though the
      // range path never drives deltas with it.
      final LspSemanticTokensResult rangeWithId =
          lspSemanticTokensRangeFromJson(<String, Object?>{
            'resultId': 'r1',
            'data': <int>[0, 0, 4, 0, 0],
          }, _legend);
      expect(rangeWithId.resultId, 'r1');
      expect(rangeWithId.toSemanticTokens().resultId, 'r1');
      expect(rangeWithId.toSemanticTokens().rawData, <int>[0, 0, 4, 0, 0]);
    });

    test('projection keeps rawData when the server omitted resultId', () {
      final LspSemanticTokensResult result = lspSemanticTokensFullFromJson(
        <String, Object?>{
          'data': <int>[0, 0, 4, 0, 0],
        },
        _legend,
      );
      final SemanticTokens projected = result.toSemanticTokens();
      // LSP `resultId` is optional; absent means the next request cannot ask
      // for a delta (`SemanticTokens.resultId?: string`).
      expect(projected.resultId, isNull);
      expect(projected.rawData, <int>[0, 0, 4, 0, 0]);
      expect(projected.data.single.tokenType, 'namespace');
    });
  });

  group('document color', () {
    test('floating channels map to 8-bit MonacoColor and back', () {
      final MonacoColor color = lspColorFromJson(<String, Object?>{
        'red': 1.0,
        'green': 0.5,
        'blue': 0.0,
        'alpha': 1.0,
      });
      expect(color, const MonacoColor(0xFFFF8000));
      expect(color.red, 255);
      expect(color.green, 128);
      expect(color.blue, 0);
      expect(color.alpha, 255);

      expect(monacoColorToLspColor(color), <String, Object?>{
        'red': 1.0,
        'green': 128 / 255.0,
        'blue': 0.0,
        'alpha': 1.0,
      });

      // Out-of-range channels are clamped; alpha rounds to 8 bits.
      final MonacoColor clamped = lspColorFromJson(<String, Object?>{
        'red': 2.0,
        'green': -1.0,
        'blue': 0.0,
        'alpha': 0.5,
      });
      expect(clamped.red, 255);
      expect(clamped.green, 0);
      expect(clamped.alpha, 128);

      expect(
        () => lspColorFromJson(<String, Object?>{
          'red': 1.0,
          'green': 0.0,
          'blue': 0.0,
        }),
        throwsFormatException,
      );
    });

    test(
      'color information and presentations parse, skip malformed entries',
      () {
        final List<MonacoColorInformation>? colors = lspDocumentColorsFromJson(
          <Object?>[
            <String, Object?>{
              'range': _range(0, 0, 0, 7),
              'color': <String, Object?>{
                'red': 0.0,
                'green': 0.0,
                'blue': 0.0,
                'alpha': 0.0,
              },
            },
            <String, Object?>{'range': _range(0, 0, 0, 1)},
            'not-an-object',
          ],
        );
        expect(colors, hasLength(1));
        expect(colors!.single.range, Range(1, 1, 1, 8));
        expect(colors.single.color, const MonacoColor(0x00000000));

        final List<LspColorPresentation>? presentations =
            lspColorPresentationsFromJson(<Object?>[
              <String, Object?>{
                'label': '#FF8000',
                'textEdit': <String, Object?>{
                  'range': _range(0, 0, 0, 7),
                  'newText': '#FF8000',
                },
                'additionalTextEdits': <Object?>[
                  <String, Object?>{
                    'range': _range(2, 0, 2, 0),
                    'newText': '// color',
                  },
                ],
              },
              <String, Object?>{'textEdit': <String, Object?>{}},
              <String, Object?>{'label': 'rgb(255, 128, 0)'},
            ]);
        expect(presentations, hasLength(2));
        expect(presentations![0].label, '#FF8000');
        expect(presentations[0].textEdit!.newText, '#FF8000');
        expect(presentations[0].additionalTextEdits.single.newText, '// color');
        expect(presentations[1].label, 'rgb(255, 128, 0)');
        expect(presentations[1].textEdit, isNull);
        expect(presentations[1].additionalTextEdits, isEmpty);
        expect(lspDocumentColorsFromJson(null), isNull);
        expect(lspColorPresentationsFromJson(null), isNull);
      },
    );
  });

  group('inlay hints', () {
    test(
      'string labels and label parts, kind, padding defaults and tooltip',
      () {
        final LspInlayHint typed = lspInlayHintFromJson(<String, Object?>{
          'position': <String, Object?>{'line': 0, 'character': 5},
          'label': 'int',
          'kind': 1,
          'paddingLeft': true,
          'tooltip': <String, Object?>{'kind': 'markdown', 'value': '**int**'},
          'textEdits': <Object?>[
            <String, Object?>{'range': _range(1, 0, 1, 0), 'newText': ': int'},
          ],
          'data': <String, Object?>{'id': 1},
        });
        expect(typed.position, const Position(1, 6));
        expect(typed.label, 'int');
        expect(typed.kind, InlayHintKind.type);
        expect(typed.paddingLeft, isTrue);
        expect(typed.paddingRight, isFalse);
        expect(typed.tooltip, '**int**');
        expect(typed.textEdits.single.newText, ': int');
        expect(typed.data, <String, Object?>{'id': 1});
        final MonacoInlayHint mapped = typed.toMonacoInlayHint();
        expect(mapped.position, const Position(1, 6));
        expect(mapped.label, 'int');
        expect(mapped.kind, InlayHintKind.type);
        expect(mapped.paddingLeft, isTrue);
        expect(mapped.paddingRight, isFalse);

        final LspInlayHint parts = lspInlayHintFromJson(<String, Object?>{
          'position': <String, Object?>{'line': 1, 'character': 2},
          'label': <Object?>[
            <String, Object?>{'value': 'name'},
            <String, Object?>{'value': ':'},
          ],
          'kind': 2,
        });
        expect(parts.label, 'name:');
        expect(parts.kind, InlayHintKind.parameter);
        expect(parts.paddingLeft, isFalse);
        expect(parts.paddingRight, isFalse);

        final LspInlayHint other = lspInlayHintFromJson(<String, Object?>{
          'position': <String, Object?>{'line': 0, 'character': 0},
          'label': 'x',
          'kind': 9,
        });
        expect(other.kind, InlayHintKind.other);
      },
    );

    test(
      'list skips malformed hints; toJson echoes raw or builds a payload',
      () {
        final List<LspInlayHint>? hints = lspInlayHintsFromJson(<Object?>[
          <String, Object?>{
            'position': <String, Object?>{'line': 0, 'character': 0},
            'label': 'a',
          },
          <String, Object?>{
            'position': <String, Object?>{'line': 0},
          },
          <String, Object?>{
            'position': <String, Object?>{'line': 0, 'character': 1},
            'label': 3,
          },
          'nope',
        ]);
        expect(hints, hasLength(1));
        expect(hints!.single.label, 'a');
        expect(lspInlayHintsFromJson(null), isNull);

        // Server-sent hint: raw JSON (label parts, data) is echoed verbatim.
        final LspInlayHint raw = lspInlayHintFromJson(<String, Object?>{
          'position': <String, Object?>{'line': 0, 'character': 5},
          'label': <Object?>[
            <String, Object?>{'value': 'a'},
            <String, Object?>{'value': 'b'},
          ],
          'data': <String, Object?>{'k': 1},
        });
        expect(lspInlayHintToJson(raw), <String, Object?>{
          'position': <String, Object?>{'line': 0, 'character': 5},
          'label': <Object?>[
            <String, Object?>{'value': 'a'},
            <String, Object?>{'value': 'b'},
          ],
          'data': <String, Object?>{'k': 1},
        });

        // Host-constructed hint: built from fields.
        const LspInlayHint built = LspInlayHint(
          position: Position(2, 3),
          label: 'T',
          kind: InlayHintKind.parameter,
          paddingRight: true,
          tooltip: 'tip',
          data: <String, Object?>{'k': 2},
        );
        expect(lspInlayHintToJson(built), <String, Object?>{
          'position': <String, Object?>{'line': 1, 'character': 2},
          'label': 'T',
          'kind': 2,
          'paddingRight': true,
          'tooltip': 'tip',
          'data': <String, Object?>{'k': 2},
        });
      },
    );
  });

  group('linked editing', () {
    test('ranges and JS word pattern source are preserved and compiled', () {
      final LinkedEditingRanges? ranges = lspLinkedEditingRangesFromJson(
        <String, Object?>{
          'ranges': <Object?>[_range(0, 5, 0, 9), _range(1, 2, 1, 6), 'bad'],
          'wordPattern': '[A-Za-z]+',
        },
      );
      expect(ranges, isNotNull);
      expect(ranges!.ranges, <Range>[Range(1, 6, 1, 10), Range(2, 3, 2, 7)]);
      expect(ranges.wordPatternSource, '[A-Za-z]+');
      expect(ranges.wordPattern, isNotNull);
      // The pattern is unanchored; the linked-editing contract checks that the
      // first match covers the whole reference value.
      expect(
        linkedEditingWordPatternMatches(ranges.wordPattern, 'main'),
        isTrue,
      );
      expect(
        linkedEditingWordPatternMatches(ranges.wordPattern, 'main1'),
        isFalse,
      );

      final LinkedEditingRanges? literal = lspLinkedEditingRangesFromJson(
        <String, Object?>{
          'ranges': <Object?>[_range(0, 0, 0, 1)],
          'wordPattern': r'/[\w-]+/i',
        },
      );
      expect(literal!.wordPattern!.hasMatch('aB-c'), isTrue);

      // Unsupported JS-only constructs degrade to "no word pattern" while the
      // source is still preserved.
      final LinkedEditingRanges? unsupported = lspLinkedEditingRangesFromJson(
        <String, Object?>{
          'ranges': <Object?>[_range(0, 0, 0, 1)],
          'wordPattern': r'(?P<name>a)',
        },
      );
      expect(unsupported!.wordPatternSource, r'(?P<name>a)');
      expect(unsupported.wordPattern, isNull);

      final LinkedEditingRanges? empty = lspLinkedEditingRangesFromJson(
        <String, Object?>{'ranges': <Object?>[]},
      );
      expect(empty!.ranges, isEmpty);
      expect(empty.wordPattern, isNull);
      expect(lspLinkedEditingRangesFromJson(null), isNull);
      expect(
        () => lspLinkedEditingRangesFromJson(<String, Object?>{}),
        throwsFormatException,
      );
    });
  });

  group('workspace symbols', () {
    test('Location keeps its range; uri-only location falls back to 1:1', () {
      final List<WorkspaceSymbol>? symbols = lspWorkspaceSymbolsFromJson(
        <Object?>[
          <String, Object?>{
            'name': 'main',
            'kind': 12,
            'containerName': 'Main',
            'location': <String, Object?>{
              'uri': 'file:///a.dart',
              'range': _range(0, 5, 0, 9),
            },
          },
          <String, Object?>{
            'name': 'Other',
            'kind': 5,
            'location': <String, Object?>{'uri': 'file:///b.dart'},
          },
          <String, Object?>{
            'name': 'NoLocation',
            'kind': 5,
            'location': <String, Object?>{},
          },
          'bad',
        ],
      );
      expect(symbols, hasLength(2));
      expect(symbols![0].name, 'main');
      expect(symbols[0].kind, 'function');
      expect(symbols[0].containerName, 'Main');
      expect(symbols[0].location.uri, 'file:///a.dart');
      expect(symbols[0].location.range, Range(1, 6, 1, 10));
      expect(symbols[1].name, 'Other');
      expect(symbols[1].kind, 'class');
      expect(symbols[1].location.uri, 'file:///b.dart');
      expect(symbols[1].location.range, Range(1, 1, 1, 1));
      expect(lspWorkspaceSymbolsFromJson(null), isNull);
    });
  });

  group('code lens', () {
    test('parses command/data and re-encodes raw or host-built lenses', () {
      final LspCodeLens lens = lspCodeLensFromJson(<String, Object?>{
        'range': _range(0, 5, 0, 9),
        'command': <String, Object?>{
          'title': 'Run',
          'command': 'tool.run',
          'arguments': <Object?>[1, 'x'],
        },
        'data': <String, Object?>{'lens': 1},
      });
      expect(lens.range, Range(1, 6, 1, 10));
      expect(lens.command!.command, 'tool.run');
      expect(lens.command!.title, 'Run');
      expect(lens.command!.arguments, <Object?>[1, 'x']);
      expect(lens.data, <String, Object?>{'lens': 1});
      final MonacoCodeLens mapped = lens.toMonacoCodeLens();
      expect(mapped.range, Range(1, 6, 1, 10));
      expect(mapped.command!.id, 'tool.run');
      expect(mapped.command!.title, 'Run');
      expect(mapped.command!.arguments, <Object?>[1, 'x']);

      expect(lspCodeLensToJson(lens), <String, Object?>{
        'range': _range(0, 5, 0, 9),
        'command': <String, Object?>{
          'title': 'Run',
          'command': 'tool.run',
          'arguments': <Object?>[1, 'x'],
        },
        'data': <String, Object?>{'lens': 1},
      });

      final LspCodeLens built = LspCodeLens(
        range: Range(2, 1, 2, 4),
        command: LspCommand(command: 'c', title: 'T'),
      );
      expect(lspCodeLensToJson(built), <String, Object?>{
        'range': _range(1, 0, 1, 3),
        'command': <String, Object?>{'title': 'T', 'command': 'c'},
      });

      final List<LspCodeLens>? lenses = lspCodeLensesFromJson(<Object?>[
        <String, Object?>{
          'range': _range(0, 0, 0, 1),
          'data': <String, Object?>{'a': 1},
        },
        <String, Object?>{
          'command': <String, Object?>{'command': 'x'},
        },
        'bad',
      ]);
      expect(lenses, hasLength(1));
      expect(lenses!.single.command, isNull);
      expect(lspCodeLensesFromJson(null), isNull);
    });
  });

  group('document links', () {
    test('rich links preserve data and re-encode raw JSON', () {
      final List<LspDocumentLink>? links = lspDocumentLinksDetailedFromJson(
        <Object?>[
          <String, Object?>{
            'range': _range(0, 5, 0, 9),
            'target': 'file:///b.dart',
            'tooltip': 'tip',
            'data': <String, Object?>{'id': 7},
          },
          <String, Object?>{'range': _range(0, 0, 0, 1)},
          <String, Object?>{'target': 'x'},
        ],
      );
      expect(links, hasLength(2));
      expect(links![0].range, Range(1, 6, 1, 10));
      expect(links[0].target, 'file:///b.dart');
      expect(links[0].tooltip, 'tip');
      expect(links[0].data, <String, Object?>{'id': 7});
      final MonacoDocumentLink mapped = links[0].toMonacoDocumentLink();
      expect(mapped.range, Range(1, 6, 1, 10));
      expect(mapped.target, 'file:///b.dart');
      expect(mapped.tooltip, 'tip');
      expect(links[1].target, isNull);

      expect(lspDocumentLinkToJson(links[0]), <String, Object?>{
        'range': _range(0, 5, 0, 9),
        'target': 'file:///b.dart',
        'tooltip': 'tip',
        'data': <String, Object?>{'id': 7},
      });

      final LspDocumentLink built = LspDocumentLink(
        range: Range(1, 1, 1, 2),
        target: 'file:///c.dart',
        data: <String, Object?>{'x': 1},
      );
      expect(lspDocumentLinkToJson(built), <String, Object?>{
        'range': _range(0, 0, 0, 1),
        'target': 'file:///c.dart',
        'data': <String, Object?>{'x': 1},
      });
      expect(lspDocumentLinksDetailedFromJson(null), isNull);
    });
  });

  group('resolve re-encoding', () {
    test('completion item keeps raw JSON or builds from fields', () {
      final LspCompletionItem item = lspCompletionItemFromJson(
        <String, Object?>{
          'label': 'log',
          'kind': 3,
          'insertText': r'log(${1:x})$0',
          'insertTextFormat': 2,
          'data': <String, Object?>{'item': 'log'},
          'preselect': true,
        },
      );
      expect(item.raw, isNotNull);
      expect(lspCompletionItemToJson(item), <String, Object?>{
        'label': 'log',
        'kind': 3,
        'insertText': r'log(${1:x})$0',
        'insertTextFormat': 2,
        'data': <String, Object?>{'item': 'log'},
        'preselect': true,
      });

      final LspCompletionItem built = LspCompletionItem(
        label: 'x',
        insertText: 'x',
        kind: CompletionItemKind.method,
        detail: 'd',
        data: <String, Object?>{'k': 1},
        additionalTextEdits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 1), newText: '//'),
        ],
      );
      final Map<String, Object?> json = lspCompletionItemToJson(built);
      expect(json['label'], 'x');
      expect(json['kind'], 2);
      expect(json['detail'], 'd');
      expect(json['data'], <String, Object?>{'k': 1});
      expect(json['additionalTextEdits'], <Object?>[
        <String, Object?>{'range': _range(0, 0, 0, 0), 'newText': '//'},
      ]);
    });

    // `CompletionItemKind.tool` (`common/languages.ts:381`) has no LSP code;
    // upstream `CompletionItemKind.to` (`extHostTypeConverters.ts:1337-1339`)
    // falls back to `Property` (LSP code 10) because `Tool` is not in `_to`.
    test('Tool kind is re-encoded as Property', () {
      final LspCompletionItem builtTool = LspCompletionItem(
        label: 't',
        insertText: 't',
        kind: CompletionItemKind.tool,
      );
      expect(lspCompletionItemToJson(builtTool)['kind'], 10);
    });

    test('code action keeps raw JSON or builds a changes-only edit', () {
      final LspCodeAction action = lspCodeActionFromJson(<String, Object?>{
        'title': 'Fix',
        'kind': 'quickfix',
        'edit': <String, Object?>{
          'changes': <String, Object?>{
            'file:///a.dart': <Object?>[
              <String, Object?>{'range': _range(0, 0, 0, 1), 'newText': 'b'},
            ],
          },
        },
        'data': <String, Object?>{'action': 'fix'},
      })!;
      expect(lspCodeActionToJson(action), <String, Object?>{
        'title': 'Fix',
        'kind': 'quickfix',
        'edit': <String, Object?>{
          'changes': <String, Object?>{
            'file:///a.dart': <Object?>[
              <String, Object?>{'range': _range(0, 0, 0, 1), 'newText': 'b'},
            ],
          },
        },
        'data': <String, Object?>{'action': 'fix'},
      });

      final LspCodeAction built = LspCodeAction(
        title: 'Run',
        edit: LspWorkspaceEdit(
          edits: <LspWorkspaceTextEdit>[
            LspWorkspaceTextEdit(
              uri: 'file:///a.dart',
              range: Range(1, 1, 1, 2),
              newText: 'c',
            ),
            LspWorkspaceTextEdit(
              uri: 'file:///a.dart',
              range: Range(2, 1, 2, 2),
              newText: 'd',
            ),
          ],
        ),
        command: const LspCommand(command: 'run', title: 'Run'),
        isPreferred: true,
        data: <String, Object?>{'k': 2},
      );
      expect(lspCodeActionToJson(built), <String, Object?>{
        'title': 'Run',
        'edit': <String, Object?>{
          'changes': <String, Object?>{
            'file:///a.dart': <Object?>[
              <String, Object?>{'range': _range(0, 0, 0, 1), 'newText': 'c'},
              <String, Object?>{'range': _range(1, 0, 1, 1), 'newText': 'd'},
            ],
          },
        },
        'command': <String, Object?>{'title': 'Run', 'command': 'run'},
        'isPreferred': true,
        'data': <String, Object?>{'k': 2},
      });
    });

    test('merge overlays the response on the request object', () {
      final Map<String, Object?> merged = lspMergeResolveJson(
        <String, Object?>{
          'label': 'a',
          'data': <String, Object?>{'k': 1},
        },
        <String, Object?>{'detail': 'd'},
        'Item',
      );
      expect(merged, <String, Object?>{
        'label': 'a',
        'data': <String, Object?>{'k': 1},
        'detail': 'd',
      });
      expect(
        () => lspMergeResolveJson(<String, Object?>{}, <Object?>[], 'Item'),
        throwsFormatException,
      );
    });
  });

  group('pull diagnostics', () {
    test('full report parses items and related documents', () {
      final LspPullDiagnosticsResult? report = lspPullDiagnosticsResultFromJson(
        <String, Object?>{
          'kind': 'full',
          'resultId': 'r1',
          'items': <Object?>[
            <String, Object?>{
              'range': _range(0, 0, 0, 4),
              'severity': 1,
              'message': 'bad',
              'code': 'E1',
              'source': 'fake',
            },
            <String, Object?>{'message': 'malformed'},
          ],
          'relatedDocuments': <String, Object?>{
            'file:///other.dart': <String, Object?>{
              'kind': 'full',
              'resultId': 'r-other',
              'items': <Object?>[
                <String, Object?>{
                  'range': _range(1, 0, 1, 1),
                  'severity': 2,
                  'message': 'warn',
                },
              ],
            },
            'file:///unchanged.dart': <String, Object?>{
              'kind': 'unchanged',
              'resultId': 'r-u',
            },
            'file:///bad.dart': <String, Object?>{'kind': 'nope'},
          },
        },
      );
      expect(report, isNotNull);
      expect(report!.kind, LspDocumentDiagnosticReportKind.full);
      expect(report.resultId, 'r1');
      expect(report.items, hasLength(1));
      expect(report.items.single.message, 'bad');
      expect(report.items.single.code, 'E1');
      expect(report.items.single.severity, LspDiagnosticSeverity.error);
      expect(report.items.single.toMarkerData().range, Range(1, 1, 1, 5));
      expect(report.relatedDocuments.keys, <String>[
        'file:///other.dart',
        'file:///unchanged.dart',
      ]);
      final LspRelatedDocumentDiagnostics other =
          report.relatedDocuments['file:///other.dart']!;
      expect(other.kind, LspDocumentDiagnosticReportKind.full);
      expect(other.resultId, 'r-other');
      expect(other.items.single.message, 'warn');
      final LspRelatedDocumentDiagnostics unchanged =
          report.relatedDocuments['file:///unchanged.dart']!;
      expect(unchanged.kind, LspDocumentDiagnosticReportKind.unchanged);
      expect(unchanged.resultId, 'r-u');
      expect(unchanged.items, isEmpty);
    });

    test('unchanged report, null and malformed kinds', () {
      final LspPullDiagnosticsResult? unchanged =
          lspPullDiagnosticsResultFromJson(<String, Object?>{
            'kind': 'unchanged',
            'resultId': 'r1',
          });
      expect(unchanged!.isUnchanged, isTrue);
      expect(unchanged.items, isEmpty);
      expect(lspPullDiagnosticsResultFromJson(null), isNull);
      expect(
        () => lspPullDiagnosticsResultFromJson(<String, Object?>{
          'kind': 'partial',
        }),
        throwsFormatException,
      );
      expect(
        () =>
            lspPullDiagnosticsResultFromJson(<String, Object?>{'kind': 'full'}),
        throwsFormatException,
      );
    });
  });
}
