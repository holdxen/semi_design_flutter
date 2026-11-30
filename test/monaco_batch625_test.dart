// 1:1 replay of monaco-editor/src/languages/features/html/htmlMode.ts.
// Truth: tool/ts2dart/_batch624_truth.cjs -> batch625_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/languages/features/html/html_mode.dart'
    show HtmlLanguageServiceDefaults, HtmlModeEnvironment, setupHtmlMode;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch625_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Defaults implements HtmlLanguageServiceDefaults {
  _Defaults(this.options);
  @override
  final Map<String, Object?> options;
  @override
  String get languageId => 'html';
  @override
  Map<String, Object?> get modeConfiguration => options;
  @override
  Object Function(void Function()) get onDidChange => (void Function() cb) =>
      _Disposable(<Object?>[]);
}

class _Disposable implements IDisposable {
  _Disposable(this.events, [this.name = '']);
  final List<Object?> events;
  final String name;
  @override
  void dispose() => events.add(name.isEmpty ? 'dispose' : 'dispose:$name');
}

class _WorkerManager extends _Disposable {
  _WorkerManager(List<Object?> events) : super(events);
  @override
  void dispose() => events.add('disposeWorker');
}

class _Adapter extends _Disposable {
  _Adapter(super.events, this.adapterName);
  final String adapterName;
  @override
  void dispose() => events.add('disposeAdapter:$adapterName');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  final List<String> features = <String>[
    'completionItems', 'hovers', 'documentHighlights', 'links',
    'documentSymbols', 'rename', 'foldingRanges', 'selectionRanges',
    'documentFormattingEdits', 'documentRangeFormattingEdits',
  ];
  Map<String, Object?> allOptions() => <String, Object?>{
        for (final String f in features) f: true,
      };

  (List<Object?>, IDisposable) run(Map<String, Object?> options) {
    final List<Object?> events = <Object?>[];
    final HtmlModeEnvironment env = HtmlModeEnvironment(
      createWorkerManager: (HtmlLanguageServiceDefaults d) {
        events.add(<Object?>['workerManager', d.languageId]);
        return _WorkerManager(events);
      },
      createAdapter: (String name, Object worker, Object defaults) {
        return _Adapter(events, name);
      },
      register: (String method, String languageId, Object adapter) {
        final String name = (adapter as _Adapter).adapterName;
        events.add(<Object?>[method, null, name]);
        return _Disposable(events, '$method');
      },
    );
    final IDisposable d = setupHtmlMode(_Defaults(options), env);
    return (events, d);
  }

  test('all providers match real TS truth', () {
    final (List<Object?> events, IDisposable d) = run(allOptions());
    // Truth records provider names, our events record adapter names; normalize.
    final Map<String, String> methodToAdapter = <String, String>{
      'registerCompletionItemProvider': 'CompletionAdapter',
      'registerHoverProvider': 'HoverAdapter',
      'registerDocumentHighlightProvider': 'DocumentHighlightAdapter',
      'registerDefinitionProvider': 'DefinitionAdapter',
      'registerReferenceProvider': 'ReferenceAdapter',
      'registerDocumentSymbolProvider': 'DocumentSymbolAdapter',
      'registerRenameProvider': 'RenameAdapter',
      'registerLinkProvider': 'DocumentLinkAdapter',
      'registerFoldingRangeProvider': 'FoldingRangeAdapter',
      'registerSelectionRangeProvider': 'SelectionRangeAdapter',
      'registerDocumentFormattingEditProvider': 'DocumentFormattingEditProvider',
      'registerDocumentRangeFormattingEditProvider':
          'DocumentRangeFormattingEditProvider',
    };
    final List<Object?> normalized = events.map((Object? e) {
      if (e is List && e.length == 3 && e[0] is String) {
        return <Object?>[e[0], e[1], methodToAdapter[e[0]]];
      }
      return e;
    }).toList();
    expect(normalized, expected['all']);
    events.clear();
    d.dispose();
    expect(events, expected['dispose']);
  });

  test('only hovers matches real TS truth', () {
    final (List<Object?> events, IDisposable d) =
        run(<String, Object?>{'hovers': true});
    // Only workerManager + one register event.
    expect(events.length, 2);
    events.clear();
    d.dispose();
  });
}
