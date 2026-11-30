// 1:1 replay of json/jsonWorker.ts construction, URI path utilities &
// null-document branches. Truth: tool/ts2dart/_batch652_truth.cjs -> batch652_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/features/css/css_worker.dart'
    show IWorkerContext, MirrorModel, TextDocument;
import 'package:semi_design_flutter/src/monaco/languages/features/json/json_worker.dart'
    show
        initDefaultSchemaRequestService,
        JsonLanguageServiceEnvironment,
        JsonPosition,
        JsonRange,
        JSONWorker,
        ICreateData;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch652_truth.json').readAsStringSync())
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

class _FakeResponse {
  Future<String> text() async => 'body';
}

class _Service {
  Map<String, Object?>? lastConfigure;
  List<String>? lastDoValidationUri;
  Map<String, Object?>? lastDoValidationSettings;
  List<Object?>? lastDoCompleteArgs;
  Map<String, Object?>? lastFormatOptions;
  Map<String, Object?>? lastFoldingCtx;

  Object parseJSONDocument(TextDocument d) => 'parsed-json-doc';
  Object configure(Map<String, Object?> o) => lastConfigure = o;
  List<Object> doValidation(
      TextDocument d, Object? jsonDoc, Map<String, Object?> settings) {
    lastDoValidationUri = <String>[d.uri];
    lastDoValidationSettings = settings;
    return <Object>['diag'];
  }

  Object doComplete(TextDocument d, Object? pos, Object? jsonDoc) {
    lastDoCompleteArgs = <Object?>[d.uri, pos, jsonDoc];
    return <String, Object?>{'list': true};
  }

  Object doResolve(Object item) => <String, Object?>{'item': true};
  Object doHover(TextDocument d, Object? pos, Object? jsonDoc) =>
      <String, Object?>{'hover': true};
  List<Object> format(TextDocument d, Object? range, Map<String, Object?> options) {
    lastFormatOptions = options;
    return <Object>['edit'];
  }

  bool resetSchema(String uri) => true;
  List<Object> findDocumentSymbols2(TextDocument d, Object? jsonDoc) =>
      <Object>['sym'];
  List<Object> findDocumentColors(TextDocument d, Object? jsonDoc) =>
      <Object>['color'];
  List<Object> getColorPresentations(
          TextDocument d, Object? jsonDoc, Object? color, Object? range) =>
      <Object>['pres'];
  List<Object> getFoldingRanges(TextDocument d, Map<String, Object?>? ctx) {
    lastFoldingCtx = ctx;
    return <Object>['fold'];
  }

  List<Object> getSelectionRanges(TextDocument d, List<Object?> positions, Object? jsonDoc) =>
      <Object>['sel'];
  List<Object> getMatchingSchemas(TextDocument d, Object? jsonDoc) =>
      <Object>['schema'];
}

class _Env implements JsonLanguageServiceEnvironment {
  _Env() {
    // 1:1: interfaces share no constructor body; replay the TS module-load
    // assignment of `defaultSchemaRequestService` explicitly.
    initDefaultSchemaRequestService(fetch);
  }
  Map<String, Object?>? lastOptions;
  final _Service service = _Service();

  @override
  Object Function(Map<String, Object?> options) get getLanguageService =>
      (Map<String, Object?> o) {
        lastOptions = o;
        return service;
      };
  @override
  TextDocument Function(String uri, String languageId, int version, String value)
      get createTextDocument => (String uri, String languageId, int version,
              String value) =>
          TextDocument(
              uri: uri, languageId: languageId, version: version, getText: () => value);
  @override
  Object get clientCapabilitiesLatest => <String, Object?>{'latest': true};
  @override
  Future<Object?>? Function(String)? get fetch =>
      (String url) async => _FakeResponse();
}

Map<String, Object?> _settings() => <String, Object?>{
      'validate': true,
      'allowComments': false,
      'schemas': <Map<String, Object?>>[
        <String, Object?>{'uri': 's1'}
      ],
    };

String Function(String, String) _resolveRelative(_Env env) {
  final Map<String, Object?> wsCtx =
      env.lastOptions!['workspaceContext'] as Map<String, Object?>;
  return wsCtx['resolveRelativePath'] as String Function(String, String);
}

void main() {
  group('jsonWorker.ts (1:1 truth replay)', () {
    test('constructor options + resolveRelativePath + schemaService + configure',
        () async {
      final _Env env = _Env();
      JSONWorker(
          _Ctx(<MirrorModel>[]),
          env,
          ICreateData(
            languageId: 'json',
            languageSettings: _settings(),
            enableSchemaRequest: true,
          ));
      expect(jsonEncode(env.lastOptions!['clientCapabilities']),
          _t['ctor:clientCapabilities']);
      expect(jsonEncode(env.service.lastConfigure), _t['ctor:configure']);
      final String Function(String, String) resolveRelative = _resolveRelative(env);
      expect(resolveRelative('sub/schema.json', 'file:///proj/main/a.json'),
          _t['path:rel']);
      expect(resolveRelative('sub/./d.json', 'file:///proj/main/a.json'),
          _t['path:relDot']);
      expect(resolveRelative('../up.json', 'file:///proj/main/a.json'),
          _t['path:relDotDot']);
      expect(resolveRelative('c.json', 'file:///proj/main/'),
          _t['path:relTrailingSlashBase']);
      expect(resolveRelative('/abs/schema.json', 'file:///proj/main/a.json'),
          _t['path:abs']);
      expect(resolveRelative('/x/y/', 'https://api.example.com/v1/models'),
          _t['path:absTrailingSlash']);
      expect(resolveRelative('/x/y.json', 'https://api.example.com/v1/models'),
          _t['path:absHttps']);
      final Future<String> Function(String) schemaService = env
          .lastOptions!['schemaRequestService'] as Future<String> Function(String);
      expect(await schemaService('http://x/schema.json'), _t['ctor:schemaService']);

      // enableSchemaRequest=false -> no schemaRequestService
      final _Env env2 = _Env();
      JSONWorker(
          _Ctx(<MirrorModel>[]),
          env2,
          ICreateData(
            languageId: 'json',
            languageSettings: <String, Object?>{},
            enableSchemaRequest: false,
          ));
      expect(env2.lastOptions!['schemaRequestService'] == null,
          _t['ctor2:noSchemaRequest']);
    });

    test('null-document branches', () async {
      final _Env env = _Env();
      final JSONWorker worker = JSONWorker(
        _Ctx(<MirrorModel>[]),
        env,
        ICreateData(
            languageId: 'json',
            languageSettings: <String, Object?>{},
            enableSchemaRequest: false),
      );
      final JsonPosition pos = JsonPosition(1, 2);
      expect(jsonEncode(await worker.doValidation('missing')), _t['null:doValidation']);
      expect(await worker.doComplete('missing', pos), _t['null:doComplete']);
      expect(await worker.doHover('missing', pos), _t['null:doHover']);
      expect(
          jsonEncode(await worker.format('missing', null, <String, Object?>{})),
          _t['null:format']);
      expect(jsonEncode(await worker.findDocumentSymbols('missing')),
          _t['null:findDocumentSymbols']);
      expect(jsonEncode(await worker.findDocumentColors('missing')),
          _t['null:findDocumentColors']);
      expect(
          jsonEncode(await worker.getColorPresentations(
              'missing',
              <String, Object?>{},
              JsonRange(pos, pos))),
          _t['null:getColorPresentations']);
      expect(jsonEncode(await worker.getFoldingRanges('missing')),
          _t['null:getFoldingRanges']);
      expect(
          jsonEncode(await worker.getSelectionRanges('missing', <JsonPosition>[])),
          _t['null:getSelectionRanges']);
      expect(await worker.parseJSONDocument('missing'), _t['null:parseJSONDocument']);
      expect(jsonEncode(await worker.getMatchingSchemas('missing')),
          _t['null:getMatchingSchemas']);
    });

    test('hit paths + delegation args', () async {
      final _Env env = _Env();
      final JSONWorker worker = JSONWorker(
        _Ctx(<MirrorModel>[
          MirrorModel(uri: Uri.parse('test:///a.json'), version: 7, value: '{"a":1}')
        ]),
        env,
        ICreateData(
            languageId: 'json', languageSettings: _settings(), enableSchemaRequest: true),
      );
      final TextDocument? d = worker.getTextDocument('test:///a.json');
      expect(jsonEncode(<Object?>[d!.uri, d.languageId, d.version, d.getText()]),
          _t['hit:textDocument']);
      expect(worker.getTextDocument('test:///b.json') == null, _t['hit:miss']);
      final JsonPosition pos = JsonPosition(1, 2);
      expect(jsonEncode(await worker.doResolve(<String, Object?>{'i': 1})),
          _t['hit:doResolve']);
      expect(await worker.resetSchema('test:///a.json'), _t['hit:resetSchema']);
      expect(jsonEncode(await worker.doValidation('test:///a.json')),
          _t['hit:doValidation']);
      expect(jsonEncode(env.service.lastDoValidationSettings),
          _t['hit:doValidationSettings']);
      expect(jsonEncode(await worker.doComplete('test:///a.json', pos)),
          _t['hit:doComplete']);
      final List<Object?> args = env.service.lastDoCompleteArgs!;
      expect(jsonEncode(<Object?>[
        args[0],
        <String, Object?>{'line': (args[1] as JsonPosition).line, 'character': (args[1] as JsonPosition).character},
        args[2],
      ]), _t['hit:doCompleteArgs']);
      expect(jsonEncode(await worker.doHover('test:///a.json', pos)), _t['hit:doHover']);
      expect(
          jsonEncode(await worker.format('test:///a.json', null,
              <String, Object?>{'tabSize': 4, 'insertSpaces': true})),
          _t['hit:format']);
      expect(jsonEncode(env.service.lastFormatOptions), _t['hit:formatOptions']);
      expect(jsonEncode(await worker.findDocumentSymbols('test:///a.json')),
          _t['hit:findDocumentSymbols']);
      expect(jsonEncode(await worker.findDocumentColors('test:///a.json')),
          _t['hit:findDocumentColors']);
      expect(
          jsonEncode(await worker.getColorPresentations(
              'test:///a.json',
              <String, Object?>{'red': 1},
              JsonRange(pos, pos))),
          _t['hit:getColorPresentations']);
      expect(
          jsonEncode(await worker.getFoldingRanges(
              'test:///a.json', <String, Object?>{'rangeLimit': 10})),
          _t['hit:getFoldingRanges']);
      expect(jsonEncode(env.service.lastFoldingCtx), _t['hit:getFoldingRangesCtx']);
      expect(jsonEncode(await worker.getSelectionRanges('test:///a.json', <JsonPosition>[pos])),
          _t['hit:getSelectionRanges']);
      expect(jsonEncode(await worker.parseJSONDocument('test:///a.json')),
          _t['hit:parseJSONDocument']);
      expect(jsonEncode(await worker.getMatchingSchemas('test:///a.json')),
          _t['hit:getMatchingSchemas']);
      expect(jsonEncode(<Object?>['test:///a.json', 'json', 7, '{"a":1}']),
          _t['hit:TextDocumentCreate']);
    });
  });
}
