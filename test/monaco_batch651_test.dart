// 1:1 replay of html/htmlWorker.ts construction & null branches.
// Truth: tool/ts2dart/_batch651_truth.cjs -> batch651_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/features/css/css_worker.dart'
    show IWorkerContext, MirrorModel;
import 'package:semi_design_flutter/src/monaco/languages/features/html/html_worker.dart'
    show
        HtmlLanguageServiceEnvironment,
        HtmlPosition,
        HtmlRange,
        HtmlTextDocument,
        HTMLWorker,
        ICreateData;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch651_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

class _Ctx implements IWorkerContext {
  _Ctx(this.models);
  @override
  final List<MirrorModel> models;
  @override
  List<MirrorModel> getMirrorModels() => models;
}

class _Env implements HtmlLanguageServiceEnvironment {
  _Env();
  Map<String, Object?>? lastOptions;
  List<String> providerIds = <String>[];
  Map<String, Object?>? lastFormatSettings;

  @override
  Object Function(Map<String, Object?> options) get getLanguageService =>
      (Map<String, Object?> o) {
        lastOptions = o;
        return _Service(this);
      };
  @override
  Object Function(String id, Object data) get newHTMLDataProvider =>
      (String id, Object data) {
        providerIds.add(id);
        return <String, Object?>{'provider': id};
      };
  @override
  HtmlTextDocument Function(String uri, String languageId, int version, String value)
      get createTextDocument => (String uri, String languageId, int version, String value) =>
          HtmlTextDocument(
              uri: uri, languageId: languageId, version: version, getText: () => value);
}

class _Service {
  _Service(this.env);
  final _Env env;
  Object parseHTMLDocument(HtmlTextDocument d) => 'doc';
  Object doComplete(Object? a, Object? b, Object? c, Object? d) => <String, Object?>{'list': true};
  Object doHover(Object? a, Object? b, Object? c) => <String, Object?>{'hover': true};
  List<Object> findDocumentHighlights(Object? a, Object? b, Object? c) => <Object>['hl'];
  List<Object> findDocumentLinks(Object? a, Object? b) => <Object>['link'];
  List<Object> findDocumentSymbols(Object? a, Object? b) => <Object>['sym'];
  List<Object> getFoldingRanges(Object? a, Object? b) => <Object>['fold'];
  List<Object> getSelectionRanges(Object? a, Object? b, Object? c) => <Object>['sel'];
  Object doRename(Object? a, Object? b, Object? c, Object? d) => <String, Object?>{'edit': true};
  List<Object> format(HtmlTextDocument d, Object? range, Map<String, Object?> settings) {
    env.lastFormatSettings = settings;
    return <Object>['edit'];
  }
}

void main() {
  group('htmlWorker.ts (1:1 truth replay)', () {
    test('constructor dataProviders loop + ls options', () {
      final _Env env = _Env();
      HTMLWorker(_Ctx(<MirrorModel>[]), env, ICreateData(
        languageId: 'html',
        languageSettings: <String, Object?>{
          'data': <String, Object?>{
            'useDefaultDataProvider': true,
            'dataProviders': <String, Object?>{'p1': <String, Object?>{'v': 1}, 'p2': <String, Object?>{'v': 2}},
          },
          'suggest': <String, Object?>{'a': true},
          'format': <String, Object?>{'tabSize': 2},
        },
      ));
      expect(env.providerIds, <String>['p1', 'p2']);
      final Map<String, Object?> opts = env.lastOptions!;
      final Object? dp = opts['customDataProviders'];
      final List<Object?> providers = (dp as List).cast<Object?>();
      expect(jsonEncode(<String, Object?>{
        'useDefaultDataProvider': opts['useDefaultDataProvider'],
        'customDataProviders': providers,
      }), _t['ctor:glsOptions']);
    });

    test('_getTextDocument URI match / miss', () {
      final _Env env = _Env();
      final HTMLWorker worker = HTMLWorker(
        _Ctx(<MirrorModel>[
          MirrorModel(uri: Uri.parse('test:///a.html'), version: 5, value: '<p>x</p>')
        ]),
        env,
        ICreateData(languageId: 'html', languageSettings: <String, Object?>{}),
      );
      final HtmlTextDocument? hit = worker.getTextDocument('test:///a.html');
      expect(hit, isNotNull);
      expect(jsonEncode(<Object?>[hit!.uri, hit.languageId, hit.version, hit.getText()]),
          _t['doc:hit']);
      expect(worker.getTextDocument('test:///b.html'), isNull);
    });

    test('null-document branches', () async {
      final _Env env = _Env();
      final HTMLWorker worker = HTMLWorker(
        _Ctx(<MirrorModel>[]), env,
        ICreateData(languageId: 'html', languageSettings: <String, Object?>{}));
      final HtmlPosition pos = HtmlPosition(1, 1);
      final HtmlRange range = HtmlRange(pos, pos);
      expect(await worker.doComplete('missing', pos), _t['null:doComplete']);
      expect(jsonEncode(await worker.format('missing', range, <String, Object?>{})), _t['null:format']);
      expect(await worker.doHover('missing', pos), _t['null:doHover']);
      expect(jsonEncode(await worker.findDocumentHighlights('missing', pos)), _t['null:findDocumentHighlights']);
      expect(jsonEncode(await worker.findDocumentLinks('missing')), _t['null:findDocumentLinks']);
      expect(jsonEncode(await worker.findDocumentSymbols('missing')), _t['null:findDocumentSymbols']);
      expect(jsonEncode(await worker.getFoldingRanges('missing')), _t['null:getFoldingRanges']);
      expect(jsonEncode(await worker.getSelectionRanges('missing', <HtmlPosition>[])), _t['null:getSelectionRanges']);
      expect(await worker.doRename('missing', pos, 'x'), _t['null:doRename']);
    });

    test('format settings merge order', () async {
      final _Env env = _Env();
      final HTMLWorker worker = HTMLWorker(
        _Ctx(<MirrorModel>[
          MirrorModel(uri: Uri.parse('test:///a.html'), version: 1, value: '<p>x</p>')
        ]),
        env,
        ICreateData(
            languageId: 'html',
            languageSettings: <String, Object?>{'format': <String, Object?>{'tabSize': 2}}),
      );
      await worker.format('test:///a.html', HtmlRange(HtmlPosition(1, 1), HtmlPosition(1, 2)),
          <String, Object?>{'tabSize': 4, 'newline': true});
      expect(jsonEncode(env.lastFormatSettings), _t['format:settings']);
    });
  });
}
