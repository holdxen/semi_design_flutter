// Unit tests for the pure LSP → existing-provider-type conversions.
//
// These cover the response-mapping corners that the per-provider e2e tests do
// not need a server for: kind tables, snippet expansion, LocationLink vs
// Location, WorkspaceEdit shapes, SymbolInformation filtering, prepareRename
// variants, signature parameter offsets and malformed payload handling.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, Object?> pos(int line, int character) => <String, Object?>{
  'line': line,
  'character': character,
};

Map<String, Object?> range(int sl, int sc, int el, int ec) => <String, Object?>{
  'start': pos(sl, sc),
  'end': pos(el, ec),
};

Map<String, Object?> edit(int sl, int sc, int el, int ec, String newText) =>
    <String, Object?>{'range': range(sl, sc, el, ec), 'newText': newText};

void main() {
  group('completion conversion', () {
    test('maps every LSP CompletionItemKind and falls back to text', () {
      expect(lspCompletionItemKindToMonaco(1), CompletionItemKind.text);
      expect(lspCompletionItemKindToMonaco(2), CompletionItemKind.method);
      expect(lspCompletionItemKindToMonaco(3), CompletionItemKind.function);
      expect(lspCompletionItemKindToMonaco(4), CompletionItemKind.constructor);
      expect(lspCompletionItemKindToMonaco(5), CompletionItemKind.field);
      expect(lspCompletionItemKindToMonaco(6), CompletionItemKind.variable);
      expect(lspCompletionItemKindToMonaco(7), CompletionItemKind.class_);
      expect(lspCompletionItemKindToMonaco(8), CompletionItemKind.interface);
      expect(lspCompletionItemKindToMonaco(9), CompletionItemKind.module);
      expect(lspCompletionItemKindToMonaco(10), CompletionItemKind.property);
      // Unit (11) and Color (16) have no Dart kind: both map to value.
      expect(lspCompletionItemKindToMonaco(11), CompletionItemKind.value);
      expect(lspCompletionItemKindToMonaco(12), CompletionItemKind.value);
      expect(lspCompletionItemKindToMonaco(13), CompletionItemKind.enum_);
      expect(lspCompletionItemKindToMonaco(14), CompletionItemKind.keyword);
      expect(lspCompletionItemKindToMonaco(15), CompletionItemKind.snippet);
      expect(lspCompletionItemKindToMonaco(16), CompletionItemKind.value);
      expect(lspCompletionItemKindToMonaco(17), CompletionItemKind.file);
      expect(lspCompletionItemKindToMonaco(18), CompletionItemKind.reference);
      expect(lspCompletionItemKindToMonaco(19), CompletionItemKind.folder);
      expect(lspCompletionItemKindToMonaco(20), CompletionItemKind.enumMember);
      expect(lspCompletionItemKindToMonaco(21), CompletionItemKind.constant);
      expect(lspCompletionItemKindToMonaco(22), CompletionItemKind.struct);
      expect(lspCompletionItemKindToMonaco(23), CompletionItemKind.event);
      expect(lspCompletionItemKindToMonaco(24), CompletionItemKind.operator);
      expect(
        lspCompletionItemKindToMonaco(25),
        CompletionItemKind.typeParameter,
      );
      expect(lspCompletionItemKindToMonaco(null), CompletionItemKind.text);
      expect(lspCompletionItemKindToMonaco(99), CompletionItemKind.text);
    });

    test('maps a full snippet item and preserves its rules on projection', () {
      final LspCompletionItem item = lspCompletionItemFromJson(
        <String, Object?>{
          'label': 'log',
          'kind': 3,
          'detail': 'dart:core',
          'documentation': <String, Object?>{
            'kind': 'markdown',
            'value': '**log** message',
          },
          'insertText': r'log(${1:msg})$0',
          'insertTextFormat': 2,
          'insertTextMode': 2,
          'sortText': 'a_log',
          'filterText': 'log',
          'commitCharacters': <String>['.', '('],
          'tags': <int>[1],
          'preselect': true,
          'data': <String, Object?>{'id': 7},
          'command': <String, Object?>{
            'title': 'Run log',
            'command': 'log.run',
            'arguments': <Object?>[1, 'x'],
          },
        },
      );
      expect(item.label, 'log');
      expect(item.kind, CompletionItemKind.function);
      expect(item.detail, 'dart:core');
      expect(item.documentation, '**log** message');
      expect(item.isSnippet, isTrue);
      // `insertTextFormat: 2` keeps the raw template: upstream languageclient
      // maps it to a `SnippetString` and the extension host sends the raw
      // value with `InsertAsSnippet` (`extHostLanguageFeatures.ts:1354-1358`).
      expect(item.insertText, r'log(${1:msg})$0');
      expect(item.sortText, 'a_log');
      expect(item.filterText, 'log');
      expect(item.commitCharacters, <String>['.', '(']);
      expect(item.tags, <int>[1]);
      expect(item.preselect, isTrue);
      expect(item.data, <String, Object?>{'id': 7});
      expect(
        item.insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );
      expect(item.range, isNull);
      expect(item.command!.command, 'log.run');
      expect(item.command!.title, 'Run log');
      expect(item.command!.arguments, <Object?>[1, 'x']);

      final CompletionItem projected = item.toCompletionItem();
      expect(projected.label, 'log');
      expect(projected.insertText, r'log(${1:msg})$0');
      expect(projected.kind, CompletionItemKind.function);
      expect(projected.documentation, '**log** message');
      expect(projected.commitCharacters, <String>['.', '(']);
      expect(projected.range, isNull);
      expect(
        projected.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(projected.insertAsSnippet, isTrue);
      // `additionalTextEdits`, `preselect` and `tags` (`1` = Deprecated) are
      // mapped into the port type instead of being dropped.
      expect(projected.additionalTextEdits, isEmpty);
      expect(projected.preselect, isTrue);
      expect(projected.deprecated, isTrue);
      // `command`, `data` and `insertTextMode` are mapped into the typed
      // CompletionItem fields instead of staying on the rich type only.
      expect(projected.command, isNotNull);
      expect(projected.command!.id, 'log.run');
      expect(projected.command!.title, 'Run log');
      expect(projected.command!.arguments, <Object?>[1, 'x']);
      expect(projected.data, <String, Object?>{'id': 7});
      expect(
        projected.insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );

      // The rich item can be rebuilt from the projection when the original
      // server item is not at hand (suggest-memory restore / fallback resolve
      // path); typed command/data/insertTextMode survive the round trip.
      final LspCompletionItem rebuilt = lspCompletionItemFromCompletionItem(
        projected,
      );
      expect(rebuilt.command!.command, 'log.run');
      expect(rebuilt.command!.title, 'Run log');
      expect(rebuilt.command!.arguments, <Object?>[1, 'x']);
      expect(rebuilt.data, <String, Object?>{'id': 7});
      expect(
        rebuilt.insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );
    });

    test('insertTextMode parses 1/2 and ignores unknown values', () {
      LspCompletionItem parse(Object? mode) => lspCompletionItemFromJson(
        <String, Object?>{'label': 'x', 'insertTextMode': mode},
      );
      expect(parse(1).insertTextMode, CompletionItemInsertTextMode.asIs);
      expect(
        parse(2).insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );
      expect(parse(null).insertTextMode, isNull);
      expect(parse(3).insertTextMode, isNull);
      // Other values are ignored like an omitted field; item still parses.
      expect(
        parse(1).toCompletionItem().insertTextMode,
        CompletionItemInsertTextMode.asIs,
      );
    });

    test('snippet items keep choices, nested defaults and escapes raw', () {
      final LspCompletionItem item = lspCompletionItemFromJson(
        <String, Object?>{
          'label': 'if',
          'insertText': r'if (${1:cond}) {${0}}',
          'insertTextFormat': 2,
        },
      );
      expect(item.insertText, r'if (${1:cond}) {${0}}');
      expect(item.isSnippet, isTrue);
      expect(
        item.toCompletionItem().insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );

      final LspCompletionItem plain = lspCompletionItemFromJson(
        <String, Object?>{'label': 'plain', 'insertTextFormat': 1},
      );
      expect(plain.insertText, 'plain');
      expect(plain.isSnippet, isFalse);
      expect(
        plain.toCompletionItem().insertTextRules,
        CompletionItemInsertTextRule.none,
      );
    });

    test('InsertReplaceEdit keeps both ranges and uses replace as range', () {
      final LspCompletionItem item = lspCompletionItemFromJson(
        <String, Object?>{
          'label': 'print',
          'kind': 2,
          'textEdit': <String, Object?>{
            'newText': 'print',
            'insert': range(0, 2, 0, 2),
            'replace': range(0, 2, 0, 7),
          },
          'additionalTextEdits': <Object?>[edit(2, 0, 2, 0, '// add')],
        },
      );
      expect(item.insertText, 'print');
      expect(item.range, Range(1, 3, 1, 8));
      expect(item.insertRange, Range(1, 3, 1, 3));
      expect(item.replaceRange, Range(1, 3, 1, 8));
      expect(item.additionalTextEdits, hasLength(1));
      expect(item.additionalTextEdits.single.range, Range(3, 1, 3, 1));
      expect(item.additionalTextEdits.single.newText, '// add');
      // The projection keeps both InsertReplaceEdit ranges and maps
      // `additionalTextEdits` (`extHostTypeConverters.ts:1364-1366`).
      final CompletionItem projected = item.toCompletionItem();
      expect(projected.range, Range(1, 3, 1, 8));
      expect(projected.insertRange, Range(1, 3, 1, 3));
      expect(projected.additionalTextEdits, hasLength(1));
      expect(projected.additionalTextEdits.single.range, Range(3, 1, 3, 1));
      expect(projected.additionalTextEdits.single.newText, '// add');
      expect(projected.insertTextRules, CompletionItemInsertTextRule.none);
    });

    test(
      'textEdit overrides insertText; legacy range is used when no edit',
      () {
        final LspCompletionItem withEdit = lspCompletionItemFromJson(
          <String, Object?>{
            'label': 'foo',
            'insertText': 'ignored',
            'textEdit': edit(0, 1, 0, 4, 'foo()'),
          },
        );
        expect(withEdit.insertText, 'foo()');
        expect(withEdit.range, Range(1, 2, 1, 5));

        final LspCompletionItem legacy = lspCompletionItemFromJson(
          <String, Object?>{'label': 'bar', 'range': range(1, 0, 1, 3)},
        );
        expect(legacy.insertText, 'bar');
        expect(legacy.range, Range(2, 1, 2, 4));
      },
    );

    test('CompletionList and array result shapes', () {
      final LspCompletionResult list = lspCompletionResultFromJson(
        <String, Object?>{
          'isIncomplete': true,
          'items': <Object?>[
            <String, Object?>{'label': 'a'},
            <String, Object?>{'label': 1}, // malformed: skipped
            <String, Object?>{'label': 'b'},
          ],
        },
      );
      expect(list.isIncomplete, isTrue);
      expect(list.items.map((LspCompletionItem i) => i.label), <String>[
        'a',
        'b',
      ]);
      expect(list.toCompletionList().isIncomplete, isTrue);
      expect(list.toCompletionList().items, hasLength(2));

      final LspCompletionResult array = lspCompletionResultFromJson(<Object?>[
        <String, Object?>{'label': 'x'},
      ]);
      expect(array.isIncomplete, isFalse);
      expect(array.items.single.label, 'x');

      expect(
        () => lspCompletionResultFromJson(<String, Object?>{'items': 'nope'}),
        throwsFormatException,
      );
    });
  });

  group('hover conversion', () {
    test('MarkupContent keeps value and maps range', () {
      final MonacoHover? hover = lspHoverFromJson(<String, Object?>{
        'contents': <String, Object?>{'kind': 'markdown', 'value': '**hi**'},
        'range': range(1, 2, 1, 5),
      });
      expect(hover!.contents, '**hi**');
      expect(hover.range, Range(2, 3, 2, 6));
    });

    test('MarkedString object becomes a fenced block; arrays join', () {
      expect(
        lspHoverContentsToMarkdown(<String, Object?>{
          'language': 'dart',
          'value': 'void main()',
        }),
        '```dart\nvoid main()\n```',
      );
      expect(
        lspHoverContentsToMarkdown(<Object?>[
          <String, Object?>{'language': 'dart', 'value': 'int x'},
          'plain text',
        ]),
        '```dart\nint x\n```\n\nplain text',
      );
      expect(lspHoverContentsToMarkdown('plain'), 'plain');
    });

    test('null, empty and empty-only contents yield null', () {
      expect(lspHoverFromJson(null), isNull);
      expect(lspHoverFromJson(<String, Object?>{'contents': ''}), isNull);
      expect(
        lspHoverFromJson(<String, Object?>{
          'contents': <Object?>[
            '',
            <String, Object?>{'kind': 'plaintext', 'value': ''},
          ],
        }),
        isNull,
      );
    });

    test('invalid hover payloads throw FormatException', () {
      expect(
        () => lspHoverFromJson(<String, Object?>{'contents': 42}),
        throwsFormatException,
      );
      expect(
        () => lspHoverFromJson(<String, Object?>{
          'contents': 'x',
          'range': <String, Object?>{'start': 'bad'},
        }),
        throwsFormatException,
      );
    });
  });

  group('location conversion', () {
    test('Location and LocationLink forms', () {
      final MonacoLocation location = lspLocationFromJson(<String, Object?>{
        'uri': 'file:///A.dart',
        'range': range(0, 1, 0, 4),
      });
      expect(location.uri, 'file:///A.dart');
      expect(location.range, Range(1, 2, 1, 5));

      final MonacoLocation link = lspLocationFromJson(<String, Object?>{
        'targetUri': 'file:///B.dart',
        'targetRange': range(0, 0, 2, 0),
        'targetSelectionRange': range(0, 3, 0, 6),
        'originSelectionRange': range(0, 1, 0, 2),
      });
      // targetSelectionRange is the single range the existing type can carry.
      expect(link.uri, 'file:///B.dart');
      expect(link.range, Range(1, 4, 1, 7));

      final MonacoLocation fallback = lspLocationFromJson(<String, Object?>{
        'targetUri': 'file:///C.dart',
        'targetRange': range(1, 1, 1, 3),
      });
      expect(fallback.range, Range(2, 2, 2, 4));
    });

    test('single, array and null results', () {
      expect(lspLocationsFromJson(null), isNull);
      expect(
        lspLocationsFromJson(<String, Object?>{
          'uri': 'file:///A.dart',
          'range': range(0, 0, 0, 1),
        }),
        hasLength(1),
      );
      final List<MonacoLocation>? list = lspLocationsFromJson(<Object?>[
        <String, Object?>{'uri': 'file:///A.dart', 'range': range(0, 0, 0, 1)},
        'malformed',
        <String, Object?>{'uri': 'file:///B.dart', 'range': range(0, 0, 0, 2)},
      ]);
      expect(list!.map((MonacoLocation l) => l.uri), <String>[
        'file:///A.dart',
        'file:///B.dart',
      ]);
      expect(() => lspLocationsFromJson('nope'), throwsFormatException);
    });
  });

  group('workspace edit conversion', () {
    test(
      'changes and documentChanges with versions and resource operations',
      () {
        final LspWorkspaceEdit workspace = lspWorkspaceEditFromJson(
          <String, Object?>{
            'changes': <String, Object?>{
              'file:///A.dart': <Object?>[edit(0, 0, 0, 1, 'A1'), 'bad'],
              'file:///B.dart': <Object?>[edit(0, 2, 0, 3, 'B1')],
            },
            'documentChanges': <Object?>[
              <String, Object?>{
                'textDocument': <String, Object?>{
                  'uri': 'file:///A.dart',
                  'version': 5,
                },
                'edits': <Object?>[edit(1, 0, 1, 4, 'A2')],
              },
              <String, Object?>{'kind': 'create', 'uri': 'file:///New.dart'},
              <String, Object?>{
                'kind': 'rename',
                'oldUri': 'file:///Old.dart',
                'newUri': 'file:///Renamed.dart',
              },
              <String, Object?>{'kind': 'delete', 'uri': 'file:///Dead.dart'},
            ],
          },
        );
        expect(workspace.edits, hasLength(3));
        expect(workspace.unsupportedResourceOperations, 3);
        expect(workspace.uris, <String>['file:///A.dart', 'file:///B.dart']);
        final List<LspWorkspaceTextEdit> a = workspace.editsForUri(
          'file:///a.dart',
        );
        expect(a, hasLength(2));
        expect(a[0].newText, 'A1');
        expect(a[0].version, isNull);
        expect(a[1].newText, 'A2');
        expect(a[1].version, 5);
        expect(a[1].range, Range(2, 1, 2, 5));
        expect(workspace.editsForUri(null), isEmpty);
        expect(
          workspace.textEditsForUri('file:///B.dart').single.newText,
          'B1',
        );
      },
    );

    test('empty edit and invalid shapes', () {
      final LspWorkspaceEdit empty = lspWorkspaceEditFromJson(
        <String, Object?>{},
      );
      expect(empty.isEmpty, isTrue);
      expect(empty.uris, isEmpty);
      expect(
        () =>
            lspWorkspaceEditFromJson(<String, Object?>{'changes': <Object?>[]}),
        throwsFormatException,
      );
      expect(
        () => lspWorkspaceEditFromJson(<String, Object?>{
          'changes': <String, Object?>{'file:///A.dart': 'nope'},
        }),
        throwsFormatException,
      );
    });
  });

  group('prepareRename conversion', () {
    test('range with placeholder', () {
      final RenamePrepareResult? result = lspRenamePrepareResultFromJson(
        <String, Object?>{'range': range(0, 5, 0, 9), 'placeholder': 'main'},
      );
      expect(result!.range, Range(1, 6, 1, 10));
      expect(result.placeholder, 'main');
      expect(result.rejectReason, isNull);
    });

    test('bare Range and defaultBehavior variants', () {
      final RenamePrepareResult? bare = lspRenamePrepareResultFromJson(
        range(1, 0, 1, 3),
      );
      expect(bare!.range, Range(2, 1, 2, 4));
      expect(bare.placeholder, isNull);

      final RenamePrepareResult? fallback = lspRenamePrepareResultFromJson(
        <String, Object?>{'defaultBehavior': true},
      );
      expect(fallback!.range, isNull);
      expect(fallback.rejectReason, isNull);

      final RenamePrepareResult? rejected = lspRenamePrepareResultFromJson(
        <String, Object?>{'defaultBehavior': false},
      );
      expect(rejected!.rejectReason, isNotNull);
      expect(rejected.range, isNull);

      expect(lspRenamePrepareResultFromJson(null), isNull);
      expect(
        () => lspRenamePrepareResultFromJson(<String, Object?>{'nope': 1}),
        throwsFormatException,
      );
    });
  });

  group('document symbol conversion', () {
    test('hierarchical DocumentSymbol maps kind names and children', () {
      final List<DocumentSymbol> symbols = lspDocumentSymbolsFromJson(<Object?>[
        <String, Object?>{
          'name': 'main',
          'detail': 'void',
          'kind': 12,
          'range': range(0, 0, 2, 0),
          'selectionRange': range(0, 5, 0, 9),
          'children': <Object?>[
            <String, Object?>{
              'name': 'local',
              'kind': 22,
              'range': range(1, 2, 1, 6),
              'selectionRange': range(1, 2, 1, 6),
            },
            <String, Object?>{'name': 'broken'}, // malformed: skipped
          ],
        },
      ]);
      expect(symbols, hasLength(1));
      final DocumentSymbol main = symbols.single;
      expect(main.name, 'main');
      expect(main.detail, 'void');
      expect(main.kind, 'function');
      expect(main.range, Range(1, 1, 3, 1));
      expect(main.selectionRange, Range(1, 6, 1, 10));
      expect(main.children, hasLength(1));
      expect(main.children.single.name, 'local');
      expect(main.children.single.kind, 'enumMember');
    });

    test('SymbolInformation filters by URI and maps kind', () {
      final List<DocumentSymbol> symbols = lspDocumentSymbolsFromJson(<Object?>[
        <String, Object?>{
          'name': 'inDoc',
          'kind': 5,
          'location': <String, Object?>{
            'uri': 'file:///Project/Main.dart',
            'range': range(0, 1, 0, 4),
          },
        },
        <String, Object?>{
          'name': 'elsewhere',
          'kind': 12,
          'location': <String, Object?>{
            'uri': 'file:///Project/Other.dart',
            'range': range(0, 1, 0, 4),
          },
        },
      ], uri: 'file:///project/main.dart');
      expect(symbols, hasLength(1));
      expect(symbols.single.name, 'inDoc');
      expect(symbols.single.kind, 'class');
      expect(symbols.single.range, Range(1, 2, 1, 5));
      expect(symbols.single.selectionRange, Range(1, 2, 1, 5));
    });

    test('kind table and empty/malformed inputs', () {
      expect(
        <int, String?>{
          for (final int kind in <int>[1, 3, 4, 6, 8, 10, 11, 13, 14, 25, 26])
            kind: lspSymbolKindToName(kind),
        },
        <int, String?>{
          1: 'file',
          3: 'namespace',
          4: 'package',
          6: 'method',
          8: 'field',
          10: 'enum',
          11: 'interface',
          13: 'variable',
          14: 'constant',
          25: 'operator',
          26: 'typeParameter',
        },
      );
      expect(lspSymbolKindToName(99), isNull);
      expect(lspSymbolKindToName(null), isNull);
      expect(lspDocumentSymbolsFromJson(<Object?>[]), isEmpty);
      expect(
        () => lspDocumentSymbolsFromJson(<Object?>['nope']),
        throwsFormatException,
      );
    });
  });

  group('folding range conversion', () {
    test('shifts lines by one and maps kinds', () {
      final List<MonacoFoldingRange> ranges = lspFoldingRangesFromJson(
        <Object?>[
          <String, Object?>{'startLine': 0, 'endLine': 2, 'kind': 'comment'},
          <String, Object?>{'startLine': 1, 'endLine': 5, 'kind': 'imports'},
          <String, Object?>{'startLine': 2, 'endLine': 3, 'kind': 'region'},
          <String, Object?>{'startLine': 3, 'endLine': 4, 'kind': 'custom'},
          'bad',
        ],
      );
      expect(ranges, hasLength(4));
      expect(ranges[0].startLine, 1);
      expect(ranges[0].endLine, 3);
      expect(ranges[0].kind, FoldingRangeKind.comment);
      expect(ranges[1].kind, FoldingRangeKind.imports);
      expect(ranges[2].kind, FoldingRangeKind.region);
      expect(ranges[3].startLine, 4);
      expect(ranges[3].endLine, 5);
      expect(ranges[3].kind, isNull);
      expect(
        () => lspFoldingRangesFromJson(<String, Object?>{}),
        throwsFormatException,
      );
    });
  });

  group('code action conversion', () {
    test('CodeAction and Command forms, rich and projected', () {
      final List<LspCodeAction> actions = lspCodeActionsFromJson(<Object?>[
        <String, Object?>{
          'title': 'Fix it',
          'kind': 'quickfix',
          'edit': <String, Object?>{
            'changes': <String, Object?>{
              'file:///A.dart': <Object?>[edit(0, 0, 0, 3, 'A')],
              'file:///B.dart': <Object?>[edit(0, 0, 0, 3, 'B')],
            },
          },
          'command': <String, Object?>{
            'title': 'Apply',
            'command': 'fix.apply',
            'arguments': <Object?>[1],
          },
          'isPreferred': true,
          'disabled': <String, Object?>{'reason': 'not yet'},
          'data': <String, Object?>{'id': 'x'},
        },
        <String, Object?>{
          'title': 'Run',
          'command': 'tool.run',
          'arguments': <Object?>['--flag'],
        },
        <String, Object?>{'title': 42}, // malformed: skipped
      ]);
      expect(actions, hasLength(2));

      final LspCodeAction fix = actions[0];
      expect(fix.title, 'Fix it');
      expect(fix.kind, 'quickfix');
      expect(fix.isPreferred, isTrue);
      expect(fix.disabledReason, 'not yet');
      expect(fix.data, <String, Object?>{'id': 'x'});
      expect(fix.command!.command, 'fix.apply');
      expect(fix.command!.arguments, <Object?>[1]);
      expect(fix.edit!.edits, hasLength(2));
      expect(fix.edit!.uris, <String>['file:///A.dart', 'file:///B.dart']);

      final CodeAction projected = fix.toCodeAction('file:///A.dart');
      expect(projected.title, 'Fix it');
      expect(projected.kind, 'quickfix');
      expect(projected.isPreferred, isTrue);
      expect(projected.disabled, 'not yet');
      expect(projected.command, 'fix.apply');
      // Only the current document's edit survives the existing type.
      expect(projected.edit, hasLength(1));
      expect(projected.edit.single.newText, 'A');

      final LspCodeAction command = actions[1];
      expect(command.command!.command, 'tool.run');
      expect(command.command!.title, 'Run');
      expect(command.command!.arguments, <Object?>['--flag']);
      expect(command.edit, isNull);
      final CodeAction projectedCommand = command.toCodeAction(
        'file:///A.dart',
      );
      expect(projectedCommand.command, 'tool.run');
      expect(projectedCommand.edit, isEmpty);
      expect(projectedCommand.disabled, isNull);
    });

    test('single object result and invalid shapes', () {
      final List<LspCodeAction> single = lspCodeActionsFromJson(
        <String, Object?>{'title': 'Only', 'command': 'only.cmd'},
      );
      expect(single.single.title, 'Only');
      expect(() => lspCodeActionsFromJson('nope'), throwsFormatException);
    });
  });

  group('signature help conversion', () {
    test('parameter offset labels, documentation and active clamping', () {
      final SignatureHelp? help = lspSignatureHelpFromJson(<String, Object?>{
        'signatures': <Object?>[
          <String, Object?>{
            'label': 'print(Object? object)',
            'documentation': <String, Object?>{
              'kind': 'markdown',
              'value': 'Prints.',
            },
            'parameters': <Object?>[
              <String, Object?>{
                'label': <int>[6, 20],
                'documentation': 'thing',
              },
              <String, Object?>{'label': 'extra'},
            ],
          },
        ],
        'activeSignature': 5,
        'activeParameter': 9,
      });
      expect(help!.signatures, hasLength(1));
      final SignatureInformation signature = help.signatures.single;
      expect(signature.label, 'print(Object? object)');
      expect(signature.documentation, 'Prints.');
      expect(signature.parameters[0].label, 'Object? object');
      expect(signature.parameters[0].documentation, 'thing');
      expect(signature.parameters[1].label, 'extra');
      expect(help.activeSignature, 0);
      expect(help.activeParameter, 1);
    });

    test('null and empty results yield null', () {
      expect(lspSignatureHelpFromJson(null), isNull);
      expect(
        lspSignatureHelpFromJson(<String, Object?>{'signatures': <Object?>[]}),
        isNull,
      );
      expect(
        lspSignatureHelpFromJson(<String, Object?>{
          'signatures': <Object?>['bad'],
        }),
        isNull,
      );
    });
  });

  group('highlight / selection / links', () {
    test('document highlights map kinds and skip malformed entries', () {
      final List<DocumentHighlight> highlights = lspDocumentHighlightsFromJson(
        <Object?>[
          <String, Object?>{'range': range(0, 0, 0, 2), 'kind': 1},
          <String, Object?>{'range': range(0, 3, 0, 5), 'kind': 2},
          <String, Object?>{'range': range(0, 6, 0, 8), 'kind': 3},
          <String, Object?>{'range': range(1, 0, 1, 1)},
          'bad',
        ],
      );
      expect(highlights, hasLength(4));
      expect(highlights[0].kind, DocumentHighlightKind.text);
      expect(highlights[1].kind, DocumentHighlightKind.read);
      expect(highlights[2].kind, DocumentHighlightKind.write);
      expect(highlights[3].kind, DocumentHighlightKind.text);
      expect(highlights[3].range, Range(2, 1, 2, 2));
    });

    test('selection ranges build innermost-to-outermost chains', () {
      final List<List<SelectionRange>> chains = lspSelectionRangesFromJson(
        <Object?>[
          <String, Object?>{
            'range': range(0, 1, 0, 2),
            'parent': <String, Object?>{
              'range': range(0, 0, 0, 3),
              'parent': <String, Object?>{'range': range(0, 0, 1, 0)},
            },
          },
          <String, Object?>{'range': range(1, 1, 1, 2), 'parent': 'bad'},
          'bad',
        ],
      );
      expect(chains, hasLength(3));
      expect(chains[0].map((SelectionRange r) => r.range), <Range>[
        Range(1, 2, 1, 3),
        Range(1, 1, 1, 4),
        Range(1, 1, 2, 1),
      ]);
      expect(chains[1], hasLength(1));
      expect(chains[2], isEmpty);
    });

    test('document links map target/tooltip and skip malformed entries', () {
      final List<MonacoDocumentLink> links = lspDocumentLinksFromJson(<Object?>[
        <String, Object?>{
          'range': range(0, 0, 0, 4),
          'target': 'file:///T.dart',
          'tooltip': 'open',
          'data': <String, Object?>{'x': 1},
        },
        <String, Object?>{'range': range(0, 5, 0, 6)},
        'bad',
      ]);
      expect(links, hasLength(2));
      expect(links[0].range, Range(1, 1, 1, 5));
      expect(links[0].target, 'file:///T.dart');
      expect(links[0].tooltip, 'open');
      expect(links[1].target, isNull);
      expect(links[1].tooltip, isNull);
    });
  });

  group('formatting options', () {
    test('maps tabSize and insertSpaces only', () {
      expect(
        lspFormattingOptionsToJson(
          const MonacoFormattingOptions(tabSize: 2, insertSpaces: false),
        ),
        <String, Object?>{'tabSize': 2, 'insertSpaces': false},
      );
      expect(
        lspFormattingOptionsToJson(const MonacoFormattingOptions()),
        <String, Object?>{'tabSize': 4, 'insertSpaces': true},
      );
    });

    test('text edits and text edit arrays tolerate malformed entries', () {
      final List<MonacoTextEdit> edits = lspTextEditsFromJson(<Object?>[
        edit(0, 0, 0, 2, 'x'),
        'bad',
      ]);
      expect(edits, hasLength(1));
      expect(edits.single.range, Range(1, 1, 1, 3));
      expect(
        () => lspTextEditsFromJson(<String, Object?>{}),
        throwsFormatException,
      );
    });
  });
}
