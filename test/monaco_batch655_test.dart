// 1:1 replay of typescript/languageFeatures.ts adapters & helpers.
// Truth: tool/ts2dart/_batch655_truth.cjs -> batch655_truth.json (real
// register.ts defaults + real libFileSet + real vscode-uri on the TS side).
// Worker stubs return TS-shaped payloads: maps for single objects and
// <Object?>[...] for arrays, exactly like the truth harness stubs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/standalone/standalone_enums.dart'
    as enums;
import 'package:semi_design_flutter/src/monaco/languages/features/typescript/language_features.dart'
    show
        Adapter,
        CodeActionAdaptor,
        DefinitionAdapter,
        DiagnosticsAdapter,
        DocumentHighlightAdapter,
        flattenDiagnosticMessageText,
        FormatAdapter,
        FormatHelper,
        FormatOnTypeAdapter,
        InlayHintsAdapter,
        Kind,
        LibFiles,
        OutlineAdapter,
        QuickInfoAdapter,
        ReferenceAdapter,
        RenameAdapter,
        SignatureHelpAdapter,
        SuggestAdapter,
        TsEditorModel,
        TsLanguageFeaturesEnvironment,
        TsPosition,
        TsRange;
import 'package:semi_design_flutter/src/monaco/languages/features/typescript/register.dart'
    show LanguageServiceDefaults, typescriptDefaults;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch655_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

/// 1:1: single-line ITextModel stub (offset <-> column are 1:1 shifted).
class _Model implements TsEditorModel {
  _Model(this.uriString);
  final String uriString;
  @override
  Object get uri => URI.parse(uriString);
  @override
  int getOffsetAt(Object position) => position is TsPosition
      ? position.column - 1
      : ((position as Map)['column'] as int) - 1;
  @override
  Object getPositionAt(int offset) =>
      <String, Object?>{'lineNumber': 1, 'column': offset + 1};
  @override
  Map<String, Object?> getWordUntilPosition(Object position) =>
      <String, Object?>{'startColumn': 7, 'endColumn': 8};
  @override
  bool isDisposed() => false;
  @override
  String getLanguageId() => 'typescript';
  @override
  bool isAttachedToEditor() => true;
  @override
  IDisposable onDidChangeContent(void Function() listener) => _FakeDisposable();
  @override
  IDisposable onDidChangeAttached(void Function() listener) => _FakeDisposable();
  @override
  Map<String, Object?> getOptions() =>
      <String, Object?>{'tabSize': 2, 'insertSpaces': true};
}

class _FakeDisposable implements IDisposable {
  @override
  void dispose() {}
}

/// 1:1: editor seam stub with recorded createModel calls.
class _Env implements TsLanguageFeaturesEnvironment {
  _Env();
  final List<List<Object?>> createdModels = <List<Object?>>[];

  @override
  TsEditorModel? Function(Object uri) get getModel => (Object uri) {
        return uri.toString() == 'file:///src/existing.ts'
            ? _Model(uri.toString())
            : null;
      };

  @override
  TsEditorModel Function(String value, String languageId, Object uri)
      get createModel => (String value, String languageId, Object uri) {
            createdModels.add(<Object?>[value, languageId, uri.toString()]);
            return _Model(uri.toString());
          };

  @override
  void Function(Object model, String owner, List<Map<String, Object?>> markers)
      get setModelMarkers =>
          (Object model, String owner, List<Map<String, Object?>> markers) {};

  @override
  IDisposable Function(void Function(TsEditorModel model) callback)
      get onDidCreateModel =>
          (void Function(TsEditorModel model) callback) => _FakeDisposable();

  @override
  IDisposable Function(void Function(TsEditorModel model) callback)
      get onWillDisposeModel =>
          (void Function(TsEditorModel model) callback) => _FakeDisposable();

  @override
  IDisposable Function(void Function(Object event) callback)
      get onDidChangeModelLanguage =>
          (void Function(Object event) callback) => _FakeDisposable();

  @override
  List<TsEditorModel> Function() get getModels => () => <TsEditorModel>[];

  @override
  Object Function(void Function() callback, int milliseconds)
      get setTimeoutFn => (void Function() callback, int ms) => 0;

  @override
  void Function(Object handle) get clearTimeoutFn => (Object handle) {};
}

/// 1:1: worker stub — explicit methods delegating to per-method impls.
final List<List<Object?>> workerCalls = <List<Object?>>[];
Map<String, Object? Function(List<Object?> args)> workerImpl =
    <String, Object? Function(List<Object?> args)>{};

class _WorkerStub {
  Future<Object?> _call(String name, List<Object?> args) {
    workerCalls.add(<Object?>[name, ...args]);
    return Future<Object>.value(workerImpl[name]!(args));
  }

  Future<Object?> getLibFiles() => _call('getLibFiles', <Object?>[]);
  Future<Object?> getCompletionsAtPosition(String f, int p) =>
      _call('getCompletionsAtPosition', <Object?>[f, p]);
  Future<Object?> getCompletionEntryDetails(String f, int p, String e) =>
      _call('getCompletionEntryDetails', <Object?>[f, p, e]);
  Future<Object?> getSignatureHelpItems(String f, int p, Object? o) =>
      _call('getSignatureHelpItems', <Object?>[f, p, o]);
  Future<Object?> getQuickInfoAtPosition(String f, int p) =>
      _call('getQuickInfoAtPosition', <Object?>[f, p]);
  Future<Object?> getDocumentHighlights(String f, int p, List<String> files) =>
      _call('getDocumentHighlights', <Object?>[f, p, files]);
  Future<Object?> getDefinitionAtPosition(String f, int p) =>
      _call('getDefinitionAtPosition', <Object?>[f, p]);
  Future<Object?> getReferencesAtPosition(String f, int p) =>
      _call('getReferencesAtPosition', <Object?>[f, p]);
  Future<Object?> getNavigationTree(String f) =>
      _call('getNavigationTree', <Object?>[f]);
  Future<Object?> getFormattingEditsForRange(
          String f, int s, int e, Object? o) =>
      _call('getFormattingEditsForRange', <Object?>[f, s, e, o]);
  Future<Object?> getFormattingEditsAfterKeystroke(
          String f, int p, String ch, Object? o) =>
      _call('getFormattingEditsAfterKeystroke', <Object?>[f, p, ch, o]);
  Future<Object?> getCodeFixesAtPosition(
          String f, int s, int e, List<int> codes, Object? o) =>
      _call('getCodeFixesAtPosition', <Object?>[f, s, e, codes, o]);
  Future<Object?> getRenameInfo(String f, int p, Object? o) =>
      _call('getRenameInfo', <Object?>[f, p, o]);
  Future<Object?> findRenameLocations(
          String f, int p, bool s, bool c, bool pre) =>
      _call('findRenameLocations', <Object?>[f, p, s, c, pre]);
  Future<Object?> provideInlayHints(String f, int start, int end) =>
      _call('provideInlayHints', <Object?>[f, start, end]);
}

Future<Object> _worker([List<Object?> uris = const <Object?>[]]) async {
  return _WorkerStub();
}

void _setImpl(String name, Object? Function(List<Object?> args) fn) {
  workerImpl[name] = fn;
}

Map<String, Object?> _rangeMap(Object? r) => r is TsRange
    ? <String, Object?>{
        'startLineNumber': r.startLineNumber,
        'startColumn': r.startColumn,
        'endLineNumber': r.endLineNumber,
        'endColumn': r.endColumn,
      }
    : r! as Map<String, Object?>;

Map<String, Object?> _positionMap(Object? p) => p is TsPosition
    ? <String, Object?>{'lineNumber': p.lineNumber, 'column': p.column}
    : p! as Map<String, Object?>;

void main() {
  setUp(() {
    workerCalls.clear();
    workerImpl = <String, Object? Function(List<Object?> args)>{
      'getLibFiles': (_) => <String, String>{'lib.d.ts': 'LIBCONTENT'},
    };
    typescriptDefaults.setExtraLibs(<Map<String, Object?>>[]);
  });

  group('languageFeatures.ts (1:1 truth replay)', () {
    test('flattenDiagnosticMessageText chains', () {
      expect(flattenDiagnosticMessageText('plain', '\n'), _t['flat:string']);
      expect(flattenDiagnosticMessageText(null, '\n'), _t['flat:undefined']);
      expect(
          flattenDiagnosticMessageText(<String, Object?>{
            'messageText': 'root',
            'next': <Object?>[
              <String, Object?>{
                'messageText': 'a',
                'next': <Object?>[<String, Object?>{'messageText': 'b'}],
              },
              <String, Object?>{'messageText': 'c'},
            ],
          }, '\n'),
          _t['flat:chain']);
      expect(
          flattenDiagnosticMessageText(
              <String, Object?>{
                'messageText': 'r',
                'next': <Object?>[<String, Object?>{'messageText': 'x'}],
              },
              '; ',
              1),
          _t['flat:chainSemicolon']);
    });

    test('Adapter._textSpanToRange', () {
      final _ProbeAdapter probe = _ProbeAdapter();
      expect(jsonEncode(probe.exposeTextSpan(_Model('file:///src/a.ts'),
          <String, Object?>{'start': 2, 'length': 3})),
          _t['span:range']);
    });

    test('LibFiles: isLibFile, fetch caching, getOrCreateModel', () async {
      final _Env env = _Env();
      final LibFiles libs = LibFiles(_worker, env);
      expect(libs.isLibFile(URI.parse('file:///lib.d.ts')), _t['libfile:real']);
      expect(libs.isLibFile(URI.parse('file:///src/a.ts')), _t['libfile:plain']);
      expect(libs.isLibFile(null), _t['libfile:null']);
      await libs.fetchLibFilesIfNecessary(<Object?>[URI.parse('file:///src/a.ts')]);
      expect(workerCalls.length, _t['libfile:fetchSkipped']);
      await libs.fetchLibFilesIfNecessary(<Object?>[URI.parse('file:///lib.d.ts')]);
      expect(
          workerCalls.where((List<Object?> c) => c[0] == 'getLibFiles').length,
          _t['libfile:fetched']);
      env.createdModels.clear();
      libs.getOrCreateModel('file:///lib.d.ts');
      // implies _hasFetchedLibFiles && _libFiles['lib.d.ts'] == 'LIBCONTENT'
      expect(jsonEncode(env.createdModels), _t['libfile:libModelCreated']);
      expect(libs.getOrCreateModel('file:///src/existing.ts') != null,
          _t['libfile:existing']);
      expect(libs.getOrCreateModel('file:///none.ts'), isNull);
      typescriptDefaults.addExtraLib('EXTRA', 'file:///libs/my.d.ts');
      libs.getOrCreateModel('file:///libs/my.d.ts');
      // 1:1: TS truth records createdModels.slice(-1)
      expect(jsonEncode(<Object?>[env.createdModels.last]), _t['libfile:extraLibCreated']);
    });

    test('SuggestAdapter: provide + resolve + convertKind + documentation',
        () async {
      _setImpl('getCompletionsAtPosition', (_) => <String, Object?>{
            'entries': <Object?>[
              <String, Object?>{
                'name': 'alpha',
                'kind': Kind.variable,
                'sortText': '0a'
              },
              <String, Object?>{
                'name': 'beta',
                'kind': Kind.memberFunction,
                'kindModifiers': 'deprecated',
                'replacementSpan': <String, Object?>{'start': 2, 'length': 3},
              },
              <String, Object?>{'name': 'gamma', 'kind': 'weird-kind'},
            ],
          });
      _setImpl('getCompletionEntryDetails', (_) => <String, Object?>{
            'name': 'alpha',
            'kind': Kind.function,
            'displayParts': <Object?>[
              <String, Object?>{'text': 'alpha'},
              <String, Object?>{'text': '()'},
            ],
            'documentation': <Object?>[
              <String, Object?>{'text': 'doc text'}
            ],
            'tags': <Object?>[
              <String, Object?>{
                'name': 'param',
                'text': <Object?>[
                  <String, Object?>{'text': 'x'},
                  <String, Object?>{'text': 'the x'},
                ],
              },
            ],
          });
      final SuggestAdapter suggest = SuggestAdapter(_worker);
      final _Model model = _Model('file:///src/a.ts');
      final Map<String, Object?>? completion = await suggest
          .provideCompletionItems(model, TsPosition(1, 7), <String, Object?>{}, null);
      final List<Object?> suggestions =
          completion!['suggestions']! as List<Object?>;
      expect(suggestions.length, _t['suggest:count']);
      final Map<String, Object?> first = suggestions[0]! as Map<String, Object?>;
      expect(jsonEncode(<Object?>[
        first['label'], first['insertText'], first['sortText'], first['kind'],
        first['tags'], _rangeMap(first['range']),
      ]), _t['suggest:first']);
      final Map<String, Object?> second = suggestions[1]! as Map<String, Object?>;
      expect(jsonEncode(<Object?>[
        second['label'], second['kind'], second['tags'], _rangeMap(second['range']),
      ]), _t['suggest:second']);
      final Map<String, Object?> third = suggestions[2]! as Map<String, Object?>;
      expect(third['kind'], _t['suggest:thirdKind']);
      final List<Object?> args = workerCalls.firstWhere(
          (List<Object?> c) => c[0] == 'getCompletionsAtPosition');
      expect(jsonEncode(<Object?>[args[1], args[2]]), _t['suggest:workerArgs']);
      final Map<String, Object?> resolved = await suggest.resolveCompletionItem(
          <String, Object?>{
        'uri': URI.parse('file:///src/a.ts'),
        'position': TsPosition(1, 7),
        'offset': 6,
        'label': 'alpha',
      }, null);
      expect(jsonEncode(<Object?>[
        resolved['label'], resolved['kind'], resolved['detail'],
        (resolved['documentation']! as Map)['value'],
      ]), _t['suggest:resolve']);

      expect(SuggestAdapter.convertKind(Kind.variable), _t['kind:variable']);
      expect(SuggestAdapter.convertKind(Kind.memberFunction), _t['kind:method']);
      expect(SuggestAdapter.convertKind(Kind.memberVariable), _t['kind:property']);
      expect(SuggestAdapter.convertKind(Kind.callSignature), _t['kind:call']);
      expect(SuggestAdapter.convertKind(Kind.enum_), _t['kind:enum']);
      expect(SuggestAdapter.convertKind(Kind.module), _t['kind:module']);
      expect(SuggestAdapter.convertKind(Kind.class_), _t['kind:class']);
      expect(SuggestAdapter.convertKind(Kind.interface), _t['kind:interface']);
      expect(SuggestAdapter.convertKind(Kind.warning), _t['kind:warning']);
      expect(SuggestAdapter.convertKind(Kind.primitiveType), _t['kind:primitive']);
      expect(SuggestAdapter.convertKind('nope'), _t['kind:default']);
      expect(SuggestAdapter.createDocumentationString(<String, Object?>{
        'documentation': <Object?>[<String, Object?>{'text': 'doc text'}],
        'tags': <Object?>[
          <String, Object?>{
            'name': 'param',
            'text': <Object?>[
              <String, Object?>{'text': 'x'},
              <String, Object?>{'text': 'the x'},
            ],
          },
          <String, Object?>{
            'name': 'returns',
            'text': <Object?>[<String, Object?>{'text': 'nothing'}],
          },
          <String, Object?>{'name': 'deprecated', 'text': 'old'},
          <String, Object?>{'name': 'plain'},
        ],
      }), _t['doc:string']);
    });

    test('SignatureHelpAdapter: trigger reason + provide', () async {
      expect(
          jsonEncode(SignatureHelpAdapter.toSignatureHelpTriggerReason(
              <String, Object?>{
            'triggerKind': enums.SignatureHelpTriggerKind.TriggerCharacter,
            'triggerCharacter': '(',
            'isRetrigger': true,
          })),
          _t['sig:triggerCharacter']);
      expect(
          jsonEncode(SignatureHelpAdapter.toSignatureHelpTriggerReason(
              <String, Object?>{
            'triggerKind': enums.SignatureHelpTriggerKind.TriggerCharacter,
            'triggerCharacter': '(',
          })),
          _t['sig:characterTyped']);
      expect(
          jsonEncode(SignatureHelpAdapter.toSignatureHelpTriggerReason(
              <String, Object?>{
            'triggerKind': enums.SignatureHelpTriggerKind.TriggerCharacter,
          })),
          _t['sig:invokedChar']);
      expect(
          jsonEncode(SignatureHelpAdapter.toSignatureHelpTriggerReason(
              <String, Object?>{
            'triggerKind': enums.SignatureHelpTriggerKind.ContentChange,
            'isRetrigger': true,
          })),
          _t['sig:contentChange']);
      expect(
          jsonEncode(SignatureHelpAdapter.toSignatureHelpTriggerReason(
              <String, Object?>{
            'triggerKind': enums.SignatureHelpTriggerKind.Invoke,
          })),
          _t['sig:invoke']);
      _setImpl('getSignatureHelpItems', (_) => <String, Object?>{
            'selectedItemIndex': 0,
            'argumentIndex': 1,
            'items': <Object?>[
              <String, Object?>{
                'documentation': <Object?>[
                  <String, Object?>{'text': 'sig doc'}
                ],
                'prefixDisplayParts': <Object?>[
                  <String, Object?>{'text': 'foo('}
                ],
                'parameters': <Object?>[
                  <String, Object?>{
                    'displayParts': <Object?>[
                      <String, Object?>{'text': 'a:'}
                    ],
                    'documentation': <Object?>[
                      <String, Object?>{'text': 'param a'}
                    ],
                  },
                  <String, Object?>{
                    'displayParts': <Object?>[
                      <String, Object?>{'text': 'b:'}
                    ],
                    'documentation': <Object?>[],
                  },
                ],
                'separatorDisplayParts': <Object?>[
                  <String, Object?>{'text': ', '}
                ],
                'suffixDisplayParts': <Object?>[
                  <String, Object?>{'text': '): void'}
                ],
              },
            ],
          });
      final SignatureHelpAdapter sig = SignatureHelpAdapter(_worker);
      final Map<String, Object?>? result = await sig.provideSignatureHelp(
          _Model('file:///src/a.ts'),
          TsPosition(1, 1),
          null,
          <String, Object?>{
            'triggerKind': enums.SignatureHelpTriggerKind.Invoke
          });
      final Map<String, Object?> value = result!['value']! as Map<String, Object?>;
      expect(jsonEncode(<Object?>[value['activeSignature'], value['activeParameter']]),
          _t['sig:active']);
      final Map<String, Object?> signature =
          (value['signatures']! as List<Object?>).first! as Map<String, Object?>;
      expect(signature['label'], _t['sig:label']);
      expect((signature['documentation']! as Map)['value'], _t['sig:doc']);
      final Map<String, Object?> param0 =
          (signature['parameters']! as List<Object?>).first! as Map<String, Object?>;
      expect(jsonEncode(param0), _t['sig:param0']);
    });

    test('QuickInfoAdapter: provideHover', () async {
      _setImpl('getQuickInfoAtPosition', (_) => <String, Object?>{
            'textSpan': <String, Object?>{'start': 0, 'length': 5},
            'documentation': <Object?>[
              <String, Object?>{'text': 'the a'}
            ],
            'displayParts': <Object?>[
              <String, Object?>{'text': 'const'},
              <String, Object?>{'text': ' a'},
            ],
            'tags': <Object?>[
              <String, Object?>{'name': 'deprecated', 'text': 'old'},
            ],
          });
      final QuickInfoAdapter hover = QuickInfoAdapter(_worker);
      final Map<String, Object?>? result = await hover.provideHover(
          _Model('file:///src/a.ts'), TsPosition(1, 1), null);
      expect(jsonEncode(_rangeMap(result!['range'])), _t['hover:range']);
      expect(jsonEncode((result['contents']! as List)
              .map<Object>((Object? c) => (c! as Map)['value'])
              .toList()),
          _t['hover:contents']);
    });

    test('DocumentHighlightAdapter: kinds', () async {
      _setImpl('getDocumentHighlights', (_) => <Object?>[
            <String, Object?>{
              'highlightSpans': <Object?>[
                <String, Object?>{
                  'textSpan': <String, Object?>{'start': 6, 'length': 1},
                  'kind': 'writtenReference',
                },
                <String, Object?>{
                  'textSpan': <String, Object?>{'start': 10, 'length': 1},
                  'kind': 'reference',
                },
              ],
            },
          ]);
      final DocumentHighlightAdapter hl = DocumentHighlightAdapter(_worker);
      final List<Map<String, Object?>>? result = await hl.provideDocumentHighlights(
          _Model('file:///src/a.ts'), TsPosition(1, 7), null);
      expect(result!.length, _t['hl:count']);
      expect(jsonEncode(<Object?>[_rangeMap(result[0]['range']), result[0]['kind']]),
          _t['hl:first']);
      expect(jsonEncode(<Object?>[_rangeMap(result[1]['range']), result[1]['kind']]),
          _t['hl:second']);
    });

    test('DefinitionAdapter / ReferenceAdapter with lib model creation',
        () async {
      final List<Object?> defPayload = <Object?>[
        <String, Object?>{
          'fileName': 'file:///lib.d.ts',
          'textSpan': <String, Object?>{'start': 4, 'length': 2},
        },
        <String, Object?>{
          'fileName': 'file:///none.ts',
          'textSpan': <String, Object?>{'start': 0, 'length': 1},
        },
      ];
      _setImpl('getDefinitionAtPosition', (_) => defPayload);
      _setImpl('getReferencesAtPosition', (_) => defPayload);
      final _Env defEnv = _Env();
      final LibFiles defLibs = LibFiles(_worker, defEnv);
      await defLibs
          .fetchLibFilesIfNecessary(<Object?>[URI.parse('file:///lib.d.ts')]);
      final DefinitionAdapter def = DefinitionAdapter(defLibs, _worker, defEnv);
      final List<Map<String, Object?>>? defResult = await def.provideDefinition(
          _Model('file:///src/a.ts'), TsPosition(1, 1), null);
      expect(defResult!.length, _t['def:count']);
      expect(jsonEncode(<Object?>[
        (defResult[0]['uri']! as URI).toString(),
        _rangeMap(defResult[0]['range']),
      ]), _t['def:first']);
      final _Env refEnv = _Env();
      final LibFiles refLibs = LibFiles(_worker, refEnv);
      await refLibs
          .fetchLibFilesIfNecessary(<Object?>[URI.parse('file:///lib.d.ts')]);
      final ReferenceAdapter ref = ReferenceAdapter(refLibs, _worker, refEnv);
      final List<Map<String, Object?>>? refResult = await ref.provideReferences(
          _Model('file:///src/a.ts'), TsPosition(1, 1), <String, Object?>{}, null);
      expect(refResult!.length, _t['ref:count']);
      expect(jsonEncode(<Object?>[
        (refResult[0]['uri']! as URI).toString(),
        _rangeMap(refResult[0]['range']),
      ]), _t['ref:first']);
    });

    test('OutlineAdapter: recursive symbols', () async {
      _setImpl('getNavigationTree', (_) => <String, Object?>{
            'text': '<root>',
            'kind': 'script',
            'spans': <Object?>[<String, Object?>{'start': 0, 'length': 12}],
            'childItems': <Object?>[
              <String, Object?>{
                'text': 'alpha',
                'kind': Kind.memberFunction,
                'spans': <Object?>[<String, Object?>{'start': 6, 'length': 1}],
                'childItems': <Object?>[
                  <String, Object?>{
                    'text': 'nested',
                    'kind': Kind.class_,
                    'spans': <Object?>[
                      <String, Object?>{'start': 7, 'length': 1}
                    ],
                  },
                ],
              },
              <String, Object?>{
                'text': 'beta',
                'kind': Kind.const_,
                'spans': <Object?>[<String, Object?>{'start': 10, 'length': 1}],
              },
              <String, Object?>{
                'text': 'gamma',
                'kind': 'unknown-kind',
                'spans': <Object?>[<String, Object?>{'start': 11, 'length': 1}],
              },
            ],
          });
      final OutlineAdapter outline = OutlineAdapter(_worker);
      final List<Map<String, Object?>>? result =
          await outline.provideDocumentSymbols(_Model('file:///src/a.ts'), null);
      expect(result!.length, _t['outline:count']);
      final Map<String, Object?> alpha = result[0];
      expect(jsonEncode(<Object?>[
        alpha['name'], alpha['kind'], _rangeMap(alpha['range']),
        alpha['containerName'],
        ((alpha['children']! as List)[0] as Map)['name'],
        ((alpha['children']! as List)[0] as Map)['kind'],
      ]), _t['outline:alpha']);
      final Map<String, Object?> beta = result[1];
      expect(jsonEncode(<Object?>[beta['name'], beta['kind']]), _t['outline:beta']);
      final Map<String, Object?> gamma = result[2];
      expect(jsonEncode(<Object?>[gamma['name'], gamma['kind']]), _t['outline:gamma']);
    });

    test('FormatHelper options + FormatAdapter + FormatOnTypeAdapter', () async {
      expect(
          jsonEncode(FormatHelper.convertOptions(
              <String, Object?>{'insertSpaces': true, 'tabSize': 2})),
          _t['fmt:options']);
      _setImpl('getFormattingEditsForRange', (_) => <Object?>[
            <String, Object?>{
              'newText': 'x ',
              'span': <String, Object?>{'start': 0, 'length': 1},
            },
          ]);
      _setImpl('getFormattingEditsAfterKeystroke', (_) => <Object?>[
            <String, Object?>{
              'newText': ';\n',
              'span': <String, Object?>{'start': 11, 'length': 0},
            },
          ]);
      final FormatAdapter fmt = FormatAdapter(_worker);
      final List<Map<String, Object?>>? fmtResult =
          await fmt.provideDocumentRangeFormattingEdits(_Model('file:///src/a.ts'),
              TsRange(1, 1, 1, 4), <String, Object?>{'insertSpaces': true, 'tabSize': 2}, null);
      expect(jsonEncode(fmtResult!.map(_rangeOfEdit).toList()), _t['fmt:edits']);
      final FormatOnTypeAdapter fmtOnType = FormatOnTypeAdapter(_worker);
      final List<Map<String, Object?>>? onTypeResult =
          await fmtOnType.provideOnTypeFormattingEdits(_Model('file:///src/a.ts'),
              TsPosition(1, 12), ';', <String, Object?>{'insertSpaces': false, 'tabSize': 4}, null);
      expect(jsonEncode(onTypeResult!.map(_rangeOfEdit).toList()),
          _t['fmtOnType:edits']);
    });

    test('CodeActionAdaptor: filter new-file fixes + action shape', () async {
      _setImpl('getCodeFixesAtPosition', (_) => <Object?>[
            <String, Object?>{
              'description': 'fix one',
              'changes': <Object?>[
                <String, Object?>{
                  'isNewFile': false,
                  'textChanges': <Object?>[
                    <String, Object?>{
                      'newText': 'fix',
                      'span': <String, Object?>{'start': 0, 'length': 5},
                    },
                  ],
                },
              ],
            },
            <String, Object?>{
              'description': 'new file fix',
              'changes': <Object?>[
                <String, Object?>{'isNewFile': true, 'textChanges': <Object?>[]},
              ],
            },
            <String, Object?>{
              'description': 'fix two',
              'changes': <Object?>[
                <String, Object?>{
                  'isNewFile': false,
                  'textChanges': <Object?>[
                    <String, Object?>{
                      'newText': 'fix2',
                      'span': <String, Object?>{'start': 6, 'length': 1},
                    },
                  ],
                },
              ],
            },
          ]);
      final CodeActionAdaptor codeAction = CodeActionAdaptor(_worker);
      final Map<String, Object?>? result = await codeAction.provideCodeActions(
          _Model('file:///src/a.ts'),
          TsRange(1, 1, 1, 8),
          <String, Object?>{
            'markers': <Object?>[
              <String, Object?>{'code': '2304'},
              <String, Object?>{'code': 100},
              <String, Object?>{},
            ],
          },
          null);
      final List<Object?> actions = result!['actions']! as List<Object?>;
      expect(actions.length, _t['ca:count']);
      final Map<String, Object?> first = actions[0]! as Map<String, Object?>;
      final Map<String, Object?> edit = first['edit']! as Map<String, Object?>;
      final Map<String, Object?> workspaceEdit =
          (edit['edits']! as List<Object?>).first! as Map<String, Object?>;
      final Map<String, Object?> textEdit =
          workspaceEdit['textEdit']! as Map<String, Object?>;
      expect(jsonEncode(<Object?>[
        first['title'], first['kind'], _rangeMap(textEdit['range']), textEdit['text'],
      ]), _t['ca:first']);
      final List<Object?> args = workerCalls.firstWhere(
          (List<Object?> c) => c[0] == 'getCodeFixesAtPosition');
      expect(jsonEncode(<Object?>[args[1], args[2], args[3], args[4], args[5]]),
          _t['ca:workerArgs']);
    });

    test('RenameAdapter: reject / file throw / unknown file / edits', () async {
      // 1:1: the truth sequence registered this extra lib earlier (batch655
      // harness section 3); getOrCreateModel relies on it.
      typescriptDefaults.addExtraLib('EXTRA', 'file:///libs/my.d.ts');
      final _Env env = _Env();
      final RenameAdapter rename =
          RenameAdapter(LibFiles(_worker, env), _worker, env);
      _setImpl('getRenameInfo', (_) => <String, Object?>{
            'canRename': false,
            'localizedErrorMessage': 'nope',
          });
      final Map<String, Object?>? reject = await rename.provideRenameEdits(
          _Model('file:///src/a.ts'), TsPosition(1, 1), 'zz', null);
      expect(jsonEncode(reject), _t['rename:reject']);
      _setImpl('getRenameInfo', (_) => <String, Object?>{
            'canRename': true,
            'fileToRename': 'file:///x.ts',
          });
      Object? renameThrew;
      try {
        await rename.provideRenameEdits(
            _Model('file:///src/a.ts'), TsPosition(1, 1), 'zz', null);
      } catch (e) {
        renameThrew = e is StateError ? e.message : e.toString();
      }
      expect(renameThrew, _t['rename:fileThrow']);
      _setImpl('getRenameInfo', (_) => <String, Object?>{'canRename': true});
      _setImpl('findRenameLocations', (_) => <Object?>[
            <String, Object?>{
              'fileName': 'file:///libs/my.d.ts',
              'textSpan': <String, Object?>{'start': 0, 'length': 5},
            },
          ]);
      env.createdModels.clear();
      final Map<String, Object?>? edits = await rename.provideRenameEdits(
          _Model('file:///src/a.ts'), TsPosition(1, 1), 'zz', null);
      final Map<String, Object?> edit0 =
          (edits!['edits']! as List<Object?>).first! as Map<String, Object?>;
      final Map<String, Object?> textEdit = edit0['textEdit']! as Map<String, Object?>;
      expect(jsonEncode(<Object?>[
        (edit0['resource']! as URI).toString(),
        _rangeMap(textEdit['range']),
        textEdit['text'],
      ]), _t['rename:firstEdit']);
      _setImpl('findRenameLocations', (_) => <Object?>[
            <String, Object?>{
              'fileName': 'file:///libs/my.d.ts',
              'textSpan': <String, Object?>{'start': 0, 'length': 5},
            },
            <String, Object?>{
              'fileName': 'file:///unknown.ts',
              'textSpan': <String, Object?>{'start': 0, 'length': 5},
            },
          ]);
      Object? unknownThrow;
      try {
        await rename.provideRenameEdits(
            _Model('file:///src/a.ts'), TsPosition(1, 1), 'zz', null);
      } catch (e) {
        unknownThrow = e is StateError ? e.message : e.toString();
      }
      expect(unknownThrow, _t['rename:unknownThrow']);
    });

    test('InlayHintsAdapter: hints conversion', () async {
      _setImpl('provideInlayHints', (_) => <Object?>[
            <String, Object?>{
              'text': ': number',
              'position': 6,
              'kind': 'Type',
              'other': 'kept',
            },
            <String, Object?>{'text': 'param', 'position': 10, 'kind': 'Parameter'},
            <String, Object?>{'text': 'x', 'position': 2},
          ]);
      final InlayHintsAdapter inlay = InlayHintsAdapter(_worker);
      final Map<String, Object?>? result = await inlay.provideInlayHints(
          _Model('file:///src/a.ts'), TsRange(1, 1, 1, 12), null);
      final List<Object?> hints = result!['hints']! as List<Object?>;
      expect(hints.length, _t['inlay:count']);
      final Map<String, Object?> first = hints[0]! as Map<String, Object?>;
      expect(jsonEncode(<Object?>[
        first['label'],
        _positionMap(first['position']),
        first['kind'],
        first['other'],
      ]), _t['inlay:first']);
      final Map<String, Object?> third = hints[2]! as Map<String, Object?>;
      expect(third['kind'], _t['inlay:thirdKind']);
    });

    test('DiagnosticsAdapter: severity mapping + diagnostic conversion', () {
      final _Env env = _Env();
      final _ProbeDiag diagAdapter = _ProbeDiag(
          LibFiles(_worker, env), typescriptDefaults, 'typescript', _worker, env);
      expect(jsonEncode(<Object?>[
        diagAdapter.exposeSeverity(1),
        diagAdapter.exposeSeverity(3),
        diagAdapter.exposeSeverity(0),
        diagAdapter.exposeSeverity(2),
        diagAdapter.exposeSeverity(99),
      ]), _t['diag:severity']);
      final Map<String, Object?> converted = diagAdapter.exposeConvert(
          _Model('file:///src/a.ts'),
          <String, Object?>{
            'start': 2,
            'length': 3,
            'category': 1,
            'code': 2304,
            'messageText': <String, Object?>{
              'messageText': 'root',
              'next': <Object?>[<String, Object?>{'messageText': 'sub'}],
            },
            'reportsUnnecessary': true,
            'reportsDeprecated': true,
            'relatedInformation': <Object?>[
              <String, Object?>{
                'file': <String, Object?>{'fileName': 'file:///lib.d.ts'},
                'start': 4,
                'length': 2,
                'category': 0,
                'code': 1,
                'messageText': 'rel',
              },
              <String, Object?>{
                'file': null,
                'start': 0,
                'length': 1,
                'category': 1,
                'code': 2,
                'messageText': 'self',
              },
            ],
          });
      // relatedInformation entries with a resolvable lib file are dropped
      // (the probe LibFiles has not fetched and has no matching extra lib) —
      // the remaining entry carries the model's own uri.
      final List<Object?> related =
          converted['relatedInformation']! as List<Object?>;
      final Map<String, Object?> truthMap =
          jsonDecode(_t['diag:convert']! as String)! as Map<String, Object?>;
      final List<Object?> truthRelated =
          truthMap['relatedInformation']! as List<Object?>;
      expect(jsonEncode(<Object?>[
        converted['severity'],
        converted['startLineNumber'],
        converted['startColumn'],
        converted['endLineNumber'],
        converted['endColumn'],
        converted['message'],
        converted['code'],
        converted['tags'],
        related.map<Object>((Object? r) {
          final Map<String, Object?> rel = r! as Map<String, Object?>;
          return <String, Object?>{
            'resource': (rel['resource']! as URI).toString(),
            'startLineNumber': rel['startLineNumber'],
            'startColumn': rel['startColumn'],
            'endLineNumber': rel['endLineNumber'],
            'endColumn': rel['endColumn'],
            'message': rel['message'],
          };
        }).toList(),
      ]), jsonEncode(<Object?>[
        truthMap['severity'],
        truthMap['startLineNumber'],
        truthMap['startColumn'],
        truthMap['endLineNumber'],
        truthMap['endColumn'],
        truthMap['message'],
        truthMap['code'],
        truthMap['tags'],
        truthRelated.map<Object>((Object? r) {
          final Map<String, Object?> rel = r! as Map<String, Object?>;
          return <String, Object?>{
            'resource': (rel['resource']! as Map)['external'],
            'startLineNumber': rel['startLineNumber'],
            'startColumn': rel['startColumn'],
            'endLineNumber': rel['endLineNumber'],
            'endColumn': rel['endColumn'],
            'message': rel['message'],
          };
        }).toList(),
      ]));
    });
  });
}

class _ProbeAdapter extends Adapter {
  _ProbeAdapter() : super(_worker);
  Map<String, Object?> exposeTextSpan(TsEditorModel model, Object span) =>
      textSpanToRange(model, span);
}

class _ProbeDiag extends DiagnosticsAdapter {
  _ProbeDiag(
      LibFiles libFiles,
      LanguageServiceDefaults defaults,
      String selector,
      Future<Object> Function([List<Object?> uris]) worker,
      TsLanguageFeaturesEnvironment env)
      : super(libFiles, defaults, selector, worker, env);
  Map<String, Object?> exposeConvert(TsEditorModel model, Object diag) =>
      convertDiagnostics(model, (diag as Map).cast<String, Object?>());
  int exposeSeverity(int category) =>
      tsDiagnosticCategoryToMarkerSeverity(category);
}

Map<String, Object?> _rangeOfEdit(Map<String, Object?> edit) =>
    <String, Object?>{'text': edit['text'], 'range': _rangeMap(edit['range'])};
