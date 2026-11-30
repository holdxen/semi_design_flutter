// 1:1 replay of css/cssWorker.ts dispatch & null branches.
// Truth: tool/ts2dart/_batch650_truth.cjs -> batch650_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/features/css/css_worker.dart'
    show
        CssLanguageServiceEnvironment,
        CssPosition,
        CssRange,
        CSSWorker,
        ICreateData,
        IWorkerContext,
        MirrorModel,
        TextDocument;
import 'package:semi_design_flutter/src/monaco/languages/features/css/register.dart'
    show LanguageServiceDefaultsImpl;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch650_truth.json').readAsStringSync())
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

class _Env implements CssLanguageServiceEnvironment {
  _Env(this.factoryCalls);
  final List<String> factoryCalls;
  Map<String, Object?>? lastOptions;
  Map<String, Object?>? lastFormatSettings;

  _Service _service() => _Service(this);

  Object _factory(String name) {
    factoryCalls.add(name);
    return _service();
  }

  @override
  Object Function(Map<String, Object?> options) get getCSSLanguageService =>
      (Map<String, Object?> o) {
        lastOptions = o;
        return _factory('getCSSLanguageService');
      };
  @override
  Object Function(Map<String, Object?> options) get getLESSLanguageService =>
      (Map<String, Object?> o) {
        lastOptions = o;
        return _factory('getLESSLanguageService');
      };
  @override
  Object Function(Map<String, Object?> options) get getSCSSLanguageService =>
      (Map<String, Object?> o) {
        lastOptions = o;
        return _factory('getSCSSLanguageService');
      };
  @override
  Object Function(Object data) get newCSSDataProvider => (Object d) => <String, Object?>{'provider': d};
  @override
  TextDocument Function(String uri, String languageId, int version, String value)
      get createTextDocument => TextDocument.create;
}

class _Service {
  _Service(this.env);
  final _Env env;
  void configure(Object? o) {}
  Object parseStylesheet(TextDocument d) => 'stylesheet';
  List<Object> doValidation(Object? a, Object? b) => <Object>['diag'];
  Object doComplete(Object? a, Object? b, Object? c) => <String, Object?>{'list': true};
  Object doHover(Object? a, Object? b, Object? c) => <String, Object?>{'hover': true};
  Object findDefinition(Object? a, Object? b, Object? c) => <String, Object?>{'def': true};
  List<Object> findReferences(Object? a, Object? b, Object? c) => <Object>['ref'];
  List<Object> findDocumentHighlights(Object? a, Object? b, Object? c) => <Object>['hl'];
  List<Object> findDocumentSymbols(Object? a, Object? b) => <Object>['sym'];
  List<Object> doCodeActions(Object? a, Object? b, Object? c, Object? d) => <Object>['action'];
  List<Object> findDocumentColors(Object? a, Object? b) => <Object>['color'];
  List<Object> getColorPresentations(Object? a, Object? b, Object? c, Object? d) => <Object>['pres'];
  List<Object> getFoldingRanges(Object? a, Object? b) => <Object>['fold'];
  List<Object> getSelectionRanges(Object? a, Object? b, Object? c) => <Object>['sel'];
  Object doRename(Object? a, Object? b, Object? c, Object? d) => <String, Object?>{'edit': true};
  List<Object> format(TextDocument d, Object? range, Map<String, Object?> settings) {
    env.lastFormatSettings = settings;
    return <Object>['edit'];
  }
}

LanguageServiceDefaultsImpl _defaults([Map<String, Object?>? opts]) =>
    LanguageServiceDefaultsImpl('css', opts ?? <String, Object?>{}, <String, Object?>{});

String _normOpts(Map<String, Object?>? o) {
  if (o == null) return 'null';
  final Map<String, Object?> cleaned = <String, Object?>{};
  o.forEach((String k, Object? v) {
    if (v != null) cleaned[k] = v;
  });
  return jsonEncode(cleaned);
}

void main() {
  group('cssWorker.ts (1:1 truth replay)', () {
    test('language id dispatch', () {
      for (final String id in <String>['css', 'less', 'scss']) {
        final _Env env = _Env(<String>[]);
        CSSWorker(_Ctx(<MirrorModel>[]), env, ICreateData(languageId: id, options: _defaults()));
        expect(env.factoryCalls.single, _t['dispatch:$id']);
        expect(_normOpts(env.lastOptions), _t['dispatch:$id:lsOptions']);
      }
      final _Env invalidEnv = _Env(<String>[]);
      expect(
        () => CSSWorker(_Ctx(<MirrorModel>[]), invalidEnv,
            ICreateData(languageId: 'json', options: _defaults())),
        throwsA(isA<StateError>().having((StateError e) => e.message, 'message',
            _t['dispatch:invalid'])),
      );
    });

    test('_getTextDocument URI match / miss', () {
      final _Env env = _Env(<String>[]);
      final CSSWorker worker = CSSWorker(
        _Ctx(<MirrorModel>[
          MirrorModel(
              uri: Uri.parse('test:///a.css'), version: 3, value: 'body{}')
        ]),
        env,
        ICreateData(
            languageId: 'css',
            options: _defaults(<String, Object?>{'format': <String, Object?>{'tabSize': 2}})),
      );
      final TextDocument? hit = worker.getTextDocument('test:///a.css');
      expect(hit, isNotNull);
      expect(jsonEncode(<Object?>[
        hit!.uri, hit.languageId, hit.version, hit.getText()
      ]), _t['doc:hit']);
      expect(worker.getTextDocument('test:///b.css'), isNull);
    });

    test('null-document branches', () async {
      final _Env env = _Env(<String>[]);
      final CSSWorker worker = CSSWorker(
          _Ctx(<MirrorModel>[]), env,
          ICreateData(languageId: 'css', options: _defaults()));
      final CssPosition pos = CssPosition(1, 1);
      final CssRange range = CssRange(pos, pos);
      expect(jsonEncode(await worker.doValidation('missing')), _t['null:doValidation']);
      expect(await worker.doComplete('missing', pos), _t['null:doComplete']);
      expect(await worker.doHover('missing', pos), _t['null:doHover']);
      expect(await worker.findDefinition('missing', pos), _t['null:findDefinition']);
      expect(jsonEncode(await worker.findReferences('missing', pos)), _t['null:findReferences']);
      expect(jsonEncode(await worker.findDocumentHighlights('missing', pos)), _t['null:findDocumentHighlights']);
      expect(jsonEncode(await worker.findDocumentSymbols('missing')), _t['null:findDocumentSymbols']);
      expect(jsonEncode(await worker.doCodeActions('missing', range, <String, Object?>{})), _t['null:doCodeActions']);
      expect(jsonEncode(await worker.findDocumentColors('missing')), _t['null:findDocumentColors']);
      expect(jsonEncode(await worker.getColorPresentations('missing', <String, Object?>{}, range)), _t['null:getColorPresentations']);
      expect(jsonEncode(await worker.getFoldingRanges('missing')), _t['null:getFoldingRanges']);
      expect(jsonEncode(await worker.getSelectionRanges('missing', <CssPosition>[])), _t['null:getSelectionRanges']);
      expect(await worker.doRename('missing', pos, 'x'), _t['null:doRename']);
      expect(jsonEncode(await worker.format('missing', null, <String, Object?>{})), _t['null:format']);
    });

    test('format settings merge order', () async {
      final _Env env = _Env(<String>[]);
      final CSSWorker worker = CSSWorker(
        _Ctx(<MirrorModel>[
          MirrorModel(uri: Uri.parse('test:///a.css'), version: 1, value: 'body{}')
        ]),
        env,
        ICreateData(
            languageId: 'css',
            options: _defaults(<String, Object?>{'format': <String, Object?>{'tabSize': 2}})),
      );
      await worker.format('test:///a.css', null, <String, Object?>{'tabSize': 4, 'newline': true});
      expect(jsonEncode(env.lastFormatSettings), _t['format:settings']);
    });
  });
}
