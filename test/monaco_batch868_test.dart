// batch868 replay template (record-replay, no hand-written expectations).
// Rendered into test/monaco_batch868_test.dart by tool/ts2dart/_gen_batch868.py.
//
// Real-port replay of the official
//   editor/contrib/semantic_tokens/test/browser/documentSemanticTokens.test.ts
// (574 lines, 11 tests) against the 1:1 port of
//   editor/contrib/semantic_tokens/browser/documentSemanticTokens.ts
// plus the already-ported ModelService / TextModel / LanguageService /
// LanguageFeaturesService / SemanticTokensStylingService /
// LanguageFeatureDebounceService / getSemanticTokens.
//
// Every scenario below is the official test body (setup order preserved):
// the theme / language / provider / model are created against the real port,
// FakeAsync drives the port's RunOnceScheduler / provider timers exactly like
// the official `runWithFakedTimers`, and every official assertion's observed
// value is compared with the recorded `actual` from
// tool/ts2dart/batch868_truth.json (never against an assertion's hand-written
// expectation). The same truth is mirrored in
// lib/src/monaco/editor/contrib/semantic_tokens/test/browser/
// documentSemanticTokens.test.dart, whose data table is cross-checked here.
//
// Model ids are normalized to $model0, $model1, ... by creation order within a
// test (the official ids are global), matching the recorder.
//
// The recorded truth JSON is the byte-for-byte output of
// tool/ts2dart/_batch868_truth.cjs; its md5 is embedded below.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show base64, jsonDecode, jsonEncode, utf8;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/async.dart'
    show Barrier;
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show errorHandler, setUnexpectedErrorHandler;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show DisposableStore;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/language_feature_registry.dart'
    show ILanguageFeatureModel;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageExtensionPoint, ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show ITextModelCreationOptions, TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/services/language_feature_debounce.dart'
    show
        IDebounceEnvironmentService,
        IDebounceLogService,
        LanguageFeatureDebounceService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/language_features_service.dart'
    show LanguageFeaturesService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/language_service.dart'
    show LanguageService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/model_service.dart'
    show ModelService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/semantic_tokens_provider_styling.dart'
    show
        IColorThemeForSemanticStyling,
        ILanguageServiceForSemanticStyling,
        ILogServiceForSemanticStyling;
import 'package:semi_design_flutter/src/monaco/editor/common/services/semantic_tokens_styling_service.dart'
    show
        IDocumentTokensProviderForStyling,
        IThemeServiceForSemanticStylingService,
        SemanticTokensStylingService;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/contrib/semantic_tokens/browser/document_semantic_tokens.dart'
    show DocumentSemanticTokensFeature;
import 'package:semi_design_flutter/src/monaco/editor/contrib/semantic_tokens/common/get_semantic_tokens.dart'
    show
        DocumentSemanticTokensResult,
        IDocumentSemanticTokensProvider,
        SemanticTokens,
        SemanticTokensEdits,
        SemanticTokensLegend,
        getDocumentSemanticTokens,
        isSemanticTokens;
import 'package:semi_design_flutter/src/monaco/editor/contrib/semantic_tokens/test/browser/document_semantic_tokens.test.dart'
    show
        DocumentSemanticTokensAssertion,
        DocumentSemanticTokensCase,
        documentSemanticTokensTestCases;
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/test_language_configuration_service.dart'
    show TestLanguageConfigurationService;
import 'package:semi_design_flutter/src/monaco/editor/test/common/services/test_text_resource_properties_service.dart'
    show TestTextResourcePropertiesService;
import 'package:semi_design_flutter/src/monaco/platform/configuration/test/common/test_configuration_service.dart'
    show TestConfigurationService;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/theme/common/theme.dart'
    show ColorScheme;
import 'package:semi_design_flutter/src/monaco/platform/theme/common/theme_service.dart'
    show IColorTheme, ITokenStyle;
import 'package:semi_design_flutter/src/monaco/platform/theme/test/common/test_theme_service.dart'
    show TestColorTheme, TestThemeService;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

// ---------------------------------------------------------------------------
// Embedded truth (tool/ts2dart/batch868_truth.json, byte-for-byte).
// ---------------------------------------------------------------------------
const String _truthMd5 = '7f7243fe153a4d69ccaebeebba7250cb';
const String _truthB64 =
    'eyJzb3VyY2UiOiJkb2N1bWVudFNlbWFudGljVG9rZW5zLnRlc3QudHMiLCJjYXNlcyI6W3sibmFt'
    'ZSI6Ik1vZGVsU2VtYW50aWNDb2xvcmluZyA6OiB0aGVtZSBsaXN0ZW5lcnMgZG8gbm90IGdyb3cg'
    'd2l0aCBzZW1hbnRpYyBjb2xvcmluZyBtb2RlbHMiLCJza2lwcGVkIjpmYWxzZSwibW9kZWxDb3Vu'
    'dCI6MjAsIm9ic2VydmVkIjp7ImFzc2VydGlvbnMiOlt7InR5cGUiOiJkZWVwU3RyaWN0RXF1YWwi'
    'LCJhY3R1YWwiOnsiYWZ0ZXJBZGRpbmdNb2RlbHMiOjIsImFmdGVyRGlzYWJsaW5nIjoyLCJhZnRl'
    'ckVuYWJsaW5nIjoyLCJhZnRlclJlbW92aW5nTW9kZWxzIjoyfSwiZXhwZWN0ZWQiOnsiYWZ0ZXJB'
    'ZGRpbmdNb2RlbHMiOjIsImFmdGVyRGlzYWJsaW5nIjoyLCJhZnRlckVuYWJsaW5nIjoyLCJhZnRl'
    'clJlbW92aW5nTW9kZWxzIjoyfSwibWVzc2FnZSI6bnVsbH1dfX0seyJuYW1lIjoiTW9kZWxTZW1h'
    'bnRpY0NvbG9yaW5nIDo6IHRoZW1lIGNoYW5nZXMgY2xlYXIgc2VtYW50aWMgdG9rZW5zIGFuZCBy'
    'ZWZldGNoIHdpdGggdGhlIG5ldyBzdHlsaW5nIiwic2tpcHBlZCI6ZmFsc2UsIm1vZGVsQ291bnQi'
    'OjEsIm9ic2VydmVkIjp7ImFzc2VydGlvbnMiOlt7InR5cGUiOiJkZWVwU3RyaWN0RXF1YWwiLCJh'
    'Y3R1YWwiOnsiaW5pdGlhbEZvcmVncm91bmQiOjEsImNsZWFyZWRJbW1lZGlhdGVseSI6dHJ1ZSwi'
    'dXBkYXRlZEZvcmVncm91bmQiOjIsImxhc3RSZXN1bHRJZHMiOltudWxsLG51bGxdLCJyZWxlYXNl'
    'ZFJlc3VsdElkcyI6WyIxIl19LCJleHBlY3RlZCI6eyJpbml0aWFsRm9yZWdyb3VuZCI6MSwiY2xl'
    'YXJlZEltbWVkaWF0ZWx5Ijp0cnVlLCJ1cGRhdGVkRm9yZWdyb3VuZCI6MiwibGFzdFJlc3VsdElk'
    'cyI6W251bGwsbnVsbF0sInJlbGVhc2VkUmVzdWx0SWRzIjpbIjEiXX0sIm1lc3NhZ2UiOm51bGx9'
    'XX19LHsibmFtZSI6Ik1vZGVsU2VtYW50aWNDb2xvcmluZyA6OiB0aGVtZSBjaGFuZ2VzIGRvIG5v'
    'dCByZWdpc3RlciBtb2RlbHMgZGlzcG9zZWQgYnkgdG9rZW4gbGlzdGVuZXJzIiwic2tpcHBlZCI6'
    'ZmFsc2UsIm1vZGVsQ291bnQiOjIsIm9ic2VydmVkIjp7ImFzc2VydGlvbnMiOlt7InR5cGUiOiJz'
    'dHJpY3RFcXVhbCIsImFjdHVhbCI6MCwiZXhwZWN0ZWQiOjAsIm1lc3NhZ2UiOm51bGx9XX19LHsi'
    'bmFtZSI6Ik1vZGVsU2VtYW50aWNDb2xvcmluZyA6OiB0aGVtZSBjaGFuZ2VzIGNvbnRpbnVlIHJl'
    'ZnJlc2hpbmcgbW9kZWxzIGFmdGVyIGEgcHJvdmlkZXIgcmVsZWFzZSBlcnJvciIsInNraXBwZWQi'
    'OmZhbHNlLCJtb2RlbENvdW50IjoyLCJvYnNlcnZlZCI6eyJhc3NlcnRpb25zIjpbeyJ0eXBlIjoi'
    'ZGVlcFN0cmljdEVxdWFsIiwiYWN0dWFsIjp7InJlcXVlc3RzIjpbIiRtb2RlbDAiLCIkbW9kZWwx'
    'IiwiJG1vZGVsMSJdLCJyZXBvcnRlZEVycm9ycyI6WyJGYWlsZWQgdG8gcmVsZWFzZSBzZW1hbnRp'
    'YyB0b2tlbnMiXX0sImV4cGVjdGVkIjp7InJlcXVlc3RzIjpbIiRtb2RlbDAiLCIkbW9kZWwxIiwi'
    'JG1vZGVsMSJdLCJyZXBvcnRlZEVycm9ycyI6WyJGYWlsZWQgdG8gcmVsZWFzZSBzZW1hbnRpYyB0'
    'b2tlbnMiXX0sIm1lc3NhZ2UiOm51bGx9XX19LHsibmFtZSI6Ik1vZGVsU2VtYW50aWNDb2xvcmlu'
    'ZyA6OiBlbmFibGluZyBzZW1hbnRpYyBjb2xvcmluZyB0aHJvdWdoIGEgdGhlbWUgaW1tZWRpYXRl'
    'bHkgZmV0Y2hlcyBvbmx5IGF0dGFjaGVkIG1vZGVscyIsInNraXBwZWQiOmZhbHNlLCJtb2RlbENv'
    'dW50IjoyLCJvYnNlcnZlZCI6eyJhc3NlcnRpb25zIjpbeyJ0eXBlIjoiZGVlcFN0cmljdEVxdWFs'
    'IiwiYWN0dWFsIjp7ImltbWVkaWF0ZWx5UmVxdWVzdGVkIjoxLCJyZXF1ZXN0ZWRNb2RlbElkcyI6'
    'WyIkbW9kZWwwIl19LCJleHBlY3RlZCI6eyJpbW1lZGlhdGVseVJlcXVlc3RlZCI6MSwicmVxdWVz'
    'dGVkTW9kZWxJZHMiOlsiJG1vZGVsMCJdfSwibWVzc2FnZSI6bnVsbH1dfX0seyJuYW1lIjoiTW9k'
    'ZWxTZW1hbnRpY0NvbG9yaW5nIDo6IERvY3VtZW50U2VtYW50aWNUb2tlbnMgc2hvdWxkIGJlIGZl'
    'dGNoZWQgd2hlbiB0aGUgcmVzdWx0IGlzIGVtcHR5IGlmIHRoZXJlIGFyZSBwZW5kaW5nIGNoYW5n'
    'ZXMiLCJza2lwcGVkIjpmYWxzZSwibW9kZWxDb3VudCI6MSwib2JzZXJ2ZWQiOnsiYXNzZXJ0aW9u'
    'cyI6W3sidHlwZSI6Im9rIiwiYWN0dWFsIjoiY2FsbGVkIG9uY2UiLCJleHBlY3RlZCI6dHJ1ZSwi'
    'bWVzc2FnZSI6bnVsbH0seyJ0eXBlIjoib2siLCJhY3R1YWwiOiJjYWxsZWQgdHdpY2UiLCJleHBl'
    'Y3RlZCI6dHJ1ZSwibWVzc2FnZSI6bnVsbH0seyJ0eXBlIjoic3RyaWN0RXF1YWwiLCJhY3R1YWwi'
    'OjIsImV4cGVjdGVkIjoyLCJtZXNzYWdlIjpudWxsfV19fSx7Im5hbWUiOiJNb2RlbFNlbWFudGlj'
    'Q29sb3JpbmcgOjogaXNzdWUgIzE0OTQxMjogVlMgQ29kZSBoYW5ncyB3aGVuIGJhZCBzZW1hbnRp'
    'YyB0b2tlbiBkYXRhIGlzIHJlY2VpdmVkIiwic2tpcHBlZCI6ZmFsc2UsIm1vZGVsQ291bnQiOjEs'
    'Im9ic2VydmVkIjp7ImFzc2VydGlvbnMiOlt7InR5cGUiOiJzdHJpY3RFcXVhbCIsImFjdHVhbCI6'
    'IjEiLCJleHBlY3RlZCI6IjEiLCJtZXNzYWdlIjpudWxsfSx7InR5cGUiOiJzdHJpY3RFcXVhbCIs'
    'ImFjdHVhbCI6IjIiLCJleHBlY3RlZCI6IjIiLCJtZXNzYWdlIjpudWxsfV19fSx7Im5hbWUiOiJN'
    'b2RlbFNlbWFudGljQ29sb3JpbmcgOjogaXNzdWUgIzMyMjU3MTogc2VtYW50aWMgdG9rZW4gZWRp'
    'dHMgY2Fubm90IGRlbGV0ZSBtb3JlIGRhdGEgdGhhbiB0aGUgcHJldmlvdXMgcmVzdWx0IGNvbnRh'
    'aW5zIiwic2tpcHBlZCI6ZmFsc2UsIm1vZGVsQ291bnQiOjEsIm9ic2VydmVkIjp7ImFzc2VydGlv'
    'bnMiOlt7InR5cGUiOiJkZWVwU3RyaWN0RXF1YWwiLCJhY3R1YWwiOnsibGFzdFJlc3VsdElkcyI6'
    'W251bGwsImZ1bGwiLG51bGxdLCJyZWxlYXNlZFJlc3VsdElkcyI6WyJmdWxsIiwiaW52YWxpZC1l'
    'ZGl0Il19LCJleHBlY3RlZCI6eyJsYXN0UmVzdWx0SWRzIjpbbnVsbCwiZnVsbCIsbnVsbF0sInJl'
    'bGVhc2VkUmVzdWx0SWRzIjpbImZ1bGwiLCJpbnZhbGlkLWVkaXQiXX0sIm1lc3NhZ2UiOm51bGx9'
    'XX19LHsibmFtZSI6Ik1vZGVsU2VtYW50aWNDb2xvcmluZyA6OiBpbnZhbGlkIHNlbWFudGljIHRv'
    'a2VuIGVkaXRzIHdpdGhvdXQgYSBwcmV2aW91cyByZXN1bHQgYXJlIG5vdCByZXRyaWVkIiwic2tp'
    'cHBlZCI6ZmFsc2UsIm1vZGVsQ291bnQiOjEsIm9ic2VydmVkIjp7ImFzc2VydGlvbnMiOlt7InR5'
    'cGUiOiJkZWVwU3RyaWN0RXF1YWwiLCJhY3R1YWwiOnsicmVxdWVzdENvdW50IjoxLCJyZWxlYXNl'
    'ZFJlc3VsdElkcyI6WyJpbnZhbGlkLWVkaXQiXX0sImV4cGVjdGVkIjp7InJlcXVlc3RDb3VudCI6'
    'MSwicmVsZWFzZWRSZXN1bHRJZHMiOlsiaW52YWxpZC1lZGl0Il19LCJtZXNzYWdlIjpudWxsfV19'
    'fSx7Im5hbWUiOiJNb2RlbFNlbWFudGljQ29sb3JpbmcgOjogaXNzdWUgIzE2MTU3Mzogb25EaWRD'
    'aGFuZ2VTZW1hbnRpY1Rva2VucyBkb2Vzbid0IGNvbnNpc3RlbnRseSB0cmlnZ2VyIHByb3ZpZGVE'
    'b2N1bWVudFNlbWFudGljVG9rZW5zIiwic2tpcHBlZCI6ZmFsc2UsIm1vZGVsQ291bnQiOjEsIm9i'
    'c2VydmVkIjp7ImFzc2VydGlvbnMiOlt7InR5cGUiOiJkZWVwU3RyaWN0RXF1YWwiLCJhY3R1YWwi'
    'OjIsImV4cGVjdGVkIjoyLCJtZXNzYWdlIjpudWxsfV19fSx7Im5hbWUiOiJNb2RlbFNlbWFudGlj'
    'Q29sb3JpbmcgOjogRG9jdW1lbnRTZW1hbnRpY1Rva2VucyBzaG91bGQgYmUgcGljayB0aGUgdG9r'
    'ZW4gcHJvdmlkZXIgd2l0aCBhY3R1YWwgaXRlbXMiLCJza2lwcGVkIjpmYWxzZSwibW9kZWxDb3Vu'
    'dCI6MSwib2JzZXJ2ZWQiOnsiYXNzZXJ0aW9ucyI6W3sidHlwZSI6Im9rIiwiYWN0dWFsIjp0cnVl'
    'LCJleHBlY3RlZCI6dHJ1ZSwibWVzc2FnZSI6bnVsbH0seyJ0eXBlIjoib2siLCJhY3R1YWwiOnRy'
    'dWUsImV4cGVjdGVkIjp0cnVlLCJtZXNzYWdlIjpudWxsfSx7InR5cGUiOiJvayIsImFjdHVhbCI6'
    'dHJ1ZSwiZXhwZWN0ZWQiOnRydWUsIm1lc3NhZ2UiOm51bGx9LHsidHlwZSI6Im9rIiwiYWN0dWFs'
    'IjoiMSIsImV4cGVjdGVkIjp0cnVlLCJtZXNzYWdlIjpudWxsfSx7InR5cGUiOiJkZWVwU3RyaWN0'
    'RXF1YWwiLCJhY3R1YWwiOlswLDEsMSwxLDEsMCwyLDEsMSwxXSwiZXhwZWN0ZWQiOlswLDEsMSwx'
    'LDEsMCwyLDEsMSwxXSwibWVzc2FnZSI6IlRva2VuIGRhdGEgcmV0dXJuZWQgZm9yIG11bHRpcGxl'
    'IHByb3ZpZGVycyAoMSkifSx7InR5cGUiOiJkZWVwU3RyaWN0RXF1YWwiLCJhY3R1YWwiOjIsImV4'
    'cGVjdGVkIjoyLCJtZXNzYWdlIjoiQ2FsbGVkIGJvdGggdG9rZW4gcHJvdmlkZXJzICgxKSJ9LHsi'
    'dHlwZSI6ImRlZXBTdHJpY3RFcXVhbCIsImFjdHVhbCI6eyJ0b2tlblR5cGVzIjpbImNsYXNzMSJd'
    'LCJ0b2tlbk1vZGlmaWVycyI6W119LCJleHBlY3RlZCI6eyJ0b2tlblR5cGVzIjpbImNsYXNzMSJd'
    'LCJ0b2tlbk1vZGlmaWVycyI6W119LCJtZXNzYWdlIjoiTGVnZW5kIG1hdGNoZXMgdGhlIHRva2Vu'
    'cyAoMSkifSx7InR5cGUiOiJvayIsImFjdHVhbCI6dHJ1ZSwiZXhwZWN0ZWQiOnRydWUsIm1lc3Nh'
    'Z2UiOm51bGx9LHsidHlwZSI6Im9rIiwiYWN0dWFsIjp0cnVlLCJleHBlY3RlZCI6dHJ1ZSwibWVz'
    'c2FnZSI6bnVsbH0seyJ0eXBlIjoib2siLCJhY3R1YWwiOnRydWUsImV4cGVjdGVkIjp0cnVlLCJt'
    'ZXNzYWdlIjpudWxsfSx7InR5cGUiOiJvayIsImFjdHVhbCI6dHJ1ZSwiZXhwZWN0ZWQiOnRydWUs'
    'Im1lc3NhZ2UiOm51bGx9LHsidHlwZSI6ImRlZXBTdHJpY3RFcXVhbCIsImFjdHVhbCI6WzIsMSwx'
    'LDEsMSwwLDIsMSwxLDFdLCJleHBlY3RlZCI6WzIsMSwxLDEsMSwwLDIsMSwxLDFdLCJtZXNzYWdl'
    'IjoiVG9rZW4gZGF0YSByZXR1cm5lZCBmb3IgbXVsdGlwbGUgcHJvdmlkZXJzICgyKSJ9LHsidHlw'
    'ZSI6ImRlZXBTdHJpY3RFcXVhbCIsImFjdHVhbCI6NCwiZXhwZWN0ZWQiOjQsIm1lc3NhZ2UiOiJD'
    'YWxsZWQgYm90aCB0b2tlbiBwcm92aWRlcnMgKDIpIn0seyJ0eXBlIjoiZGVlcFN0cmljdEVxdWFs'
    'IiwiYWN0dWFsIjp7InRva2VuVHlwZXMiOlsiY2xhc3MxIl0sInRva2VuTW9kaWZpZXJzIjpbXX0s'
    'ImV4cGVjdGVkIjp7InRva2VuVHlwZXMiOlsiY2xhc3MxIl0sInRva2VuTW9kaWZpZXJzIjpbXX0s'
    'Im1lc3NhZ2UiOiJMZWdlbmQgbWF0Y2hlcyB0aGUgdG9rZW5zICgyKSJ9XX19XX0K';

// ---------------------------------------------------------------------------
// Fake services (same nominal adapters as tool/ts2dart/_batch868_spike.cjs).
// ---------------------------------------------------------------------------
class _Inst implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Dialog {
  Future<Map<String, Object?>> confirm(Object? options) async =>
      <String, Object?>{'confirmed': true};
  Future<Object?> show(Object? options) async => null;
}

class _Notification {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
  void notify(Object? m) {}
}

class _Codec implements ILanguageIdCodec {
  _Codec(this._inner);
  final Object _inner;
  @override
  int encodeLanguageId(String languageId) =>
      (_inner as dynamic).encodeLanguageId(languageId) as int;
  @override
  String decodeLanguageId(int languageId) =>
      (_inner as dynamic).decodeLanguageId(languageId) as String;
}

class _LangForModel implements ILanguageServiceType {
  _LangForModel(this._inner);
  final LanguageService _inner;
  @override
  ILanguageIdCodec get languageIdCodec => _Codec(_inner.languageIdCodec);
  @override
  void requestRichLanguageFeatures(String languageId) =>
      _inner.requestRichLanguageFeatures(languageId);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LangForStyling implements ILanguageServiceForSemanticStyling {
  _LangForStyling(this._inner);
  final LanguageService _inner;
  @override
  int encodeLanguageId(String languageId) =>
      _inner.languageIdCodec.encodeLanguageId(languageId);
}

class _LogForStyling implements ILogServiceForSemanticStyling {
  @override
  void warn(Object message) {}
}

class _ThemeForStyling implements IThemeServiceForSemanticStylingService {
  _ThemeForStyling(this._inner);
  final TestThemeService _inner;
  @override
  IColorTheme getColorTheme() => _inner.getColorTheme();
  @override
  Event<IColorTheme> get onDidColorThemeChange =>
      _inner.onDidColorThemeChange;
}

class _DebounceLog implements IDebounceLogService {
  @override
  void trace(String message) {}
  @override
  void debug(String message) {}
}

class _DebounceEnv implements IDebounceEnvironmentService {
  @override
  bool get isBuilt => true;
  @override
  bool get isExtensionDevelopment => false;
}

class _LangConfig extends TestLanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {}

class _Theme extends TestColorTheme implements IColorThemeForSemanticStyling {
  _Theme(this._fg,
      [Map<String, String>? colors,
      ColorScheme type = ColorScheme.dark,
      bool semanticHighlighting = false])
      : super(colors, type, semanticHighlighting);
  final int? _fg;
  @override
  ITokenStyle? getTokenStyleMetadata(
          String type, List<String> modifiers, String modelLanguage) =>
      _fg == null ? null : ITokenStyle(foreground: _fg);
}

class _Harness {
  late final TestConfigurationService config;
  late final TestThemeService theme;
  late final LanguageService language;
  late final LanguageFeaturesService features;
  late final _LangConfig langConfig;
  late final UndoRedoService undoRedo;
  late final ModelService modelService;
  late final SemanticTokensStylingService styling;
  late final DisposableStore store;
  final List<String> createdModelIds = <String>[];

  void setup() {
    config = TestConfigurationService(<String, Object?>{
      'editor': <String, Object?>{'semanticHighlighting': true},
    });
    theme = TestThemeService();
    theme.setTheme(_Theme(null, <String, String>{}, ColorScheme.dark, true));
    language = LanguageService(false);
    features = LanguageFeaturesService();
    langConfig = _LangConfig();
    undoRedo = UndoRedoService(_Dialog(), _Notification());
    styling = SemanticTokensStylingService(
        _ThemeForStyling(theme), _LogForStyling(), _LangForStyling(language));
    store = DisposableStore();
    modelService = ModelService(
      config,
      TestTextResourcePropertiesService(config),
      undoRedo,
      _Inst(),
      textModelFactory: _create,
    );
  }

  TextModel createModel(Object value, Object? languageSelection) {
    final TextModel model = modelService
        .createModel(value, languageSelection as dynamic) as TextModel;
    createdModelIds.add(model.id);
    return model;
  }

  TextModel _create(Object value, Object languageIdOrSelection,
      ITextModelCreationOptions options, URI? resource) {
    return TextModel(
      value,
      languageIdOrSelection,
      options,
      associatedResource: resource,
      undoRedoService: undoRedo,
      languageService: _LangForModel(language),
      languageConfigurationService: langConfig,
      instantiationService: _Inst(),
    );
  }

  void feature() {
    DocumentSemanticTokensFeature(
      styling,
      modelService,
      theme,
      config,
      LanguageFeatureDebounceService(_DebounceLog(), _DebounceEnv()),
      features,
    );
  }

  /// Official ids are global (`$modelN`); normalize by creation order.
  Object? normalize(Object? value) {
    if (value is String) {
      String out = value;
      final List<int> order = <int>[
        for (int i = 0; i < createdModelIds.length; i++) i
      ]..sort((int a, int b) =>
          createdModelIds[b].length.compareTo(createdModelIds[a].length));
      for (final int i in order) {
        out = out.split(createdModelIds[i]).join('\$model$i');
      }
      return out;
    }
    if (value is List) return value.map(normalize).toList();
    if (value is Map) {
      return value
          .map((Object? k, Object? v) => MapEntry<Object?, Object?>(k, normalize(v)));
    }
    return value;
  }

  List<Object?> normalizeObserved(List<Object?> observed) =>
      observed.map(normalize).toList();
}

/// The official release error is an `Error` whose `message` is recorded.
class _ReleaseError implements Exception {
  _ReleaseError(this.message);
  final String message;
  @override
  String toString() => message;
}

String _errorMessage(Object? e) {
  if (e is _ReleaseError) return e.message;
  if (e is StateError) return e.message;
  return e.toString();
}

/// `getLegend` is required both by the port's styling service and by the
/// getDocumentSemanticTokens result, matching the TS structural provider.
abstract class _FakeProvider
    implements IDocumentSemanticTokensProvider, IDocumentTokensProviderForStyling {
  _FakeProvider(this.legend);
  final List<String> legend;
  @override
  SemanticTokensLegend getLegend() =>
      SemanticTokensLegend(legend, <String>[]);
  @override
  void releaseDocumentSemanticTokens(String resultId) {}
}

// ---------------------------------------------------------------------------
// Case 2/3 fixtures: a provider that records lastResultId / release.
// ---------------------------------------------------------------------------
class _SimpleProvider extends _FakeProvider {
  _SimpleProvider(this.lastResultIds, this.released)
      : super(<String>['class']);
  final List<String?> lastResultIds;
  final List<String?> released;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    lastResultIds.add(lastResultId);
    return SemanticTokens(<int>[0, 0, 5, 0, 0], '${lastResultIds.length}');
  }

  @override
  void releaseDocumentSemanticTokens(String resultId) => released.add(resultId);
}

/// Case 3/4: records `model.id`, optional throwing release.
class _IdProvider extends _FakeProvider {
  _IdProvider(this.requests, [this.onRelease]) : super(<String>['class']);
  final List<String> requests;
  final void Function(String resultId)? onRelease;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    final String id = (model as dynamic).id as String;
    requests.add(id);
    return SemanticTokens(<int>[0, 0, 5, 0, 0], id);
  }

  @override
  void releaseDocumentSemanticTokens(String resultId) => onRelease?.call(resultId);
}

/// Case 5: pending-changes re-fetch.
class _Case5Provider extends _FakeProvider {
  _Case5Provider(this.inFirstCall, this.delayFirstResult, this.secondResultProvided)
      : super(<String>['class']);
  final Barrier inFirstCall;
  final Barrier delayFirstResult;
  final Barrier secondResultProvided;
  final List<Object?> observed = <Object?>[];
  int callCount = 0;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    callCount++;
    if (callCount == 1) {
      observed.add('called once');
      inFirstCall.open();
      await delayFirstResult.wait();
      await Future<void>.delayed(Duration.zero);
      return null;
    }
    if (callCount == 2) {
      observed.add('called twice');
      secondResultProvided.open();
      return null;
    }
    throw StateError('Unexpected call');
  }
}

/// One semantic-token edit carrier matching the TS `SemanticTokensEdit`.
class _SemanticTokensEdit {
  _SemanticTokensEdit(this.start, this.deleteCount, [this.data]);
  final int start;
  final int deleteCount;
  final List<int>? data;
}

/// Case 6: full result then an invalid edits result.
class _Case6Provider extends _FakeProvider {
  _Case6Provider() : super(<String>['class']);
  int callCount = 0;
  Object? lastResult;
  String? lastResultId;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    callCount++;
    if (lastResultId == null) {
      lastResult = SemanticTokens(
          <int>[4294967293, 0, 7, 16, 0, 1, 4, 3, 11, 1], '1');
    } else {
      lastResult = SemanticTokensEdits(<Object?>[
        _SemanticTokensEdit(4294967276, 0, <int>[2, 0, 3, 11, 0])
      ], '2');
    }
    this.lastResultId = _resultIdOf(lastResult);
    return lastResult;
  }
}

String? _resultIdOf(Object? result) {
  if (result is SemanticTokens) return result.resultId;
  if (result is SemanticTokensEdits) return result.label;
  return null;
}

/// Case 7: an invalid edit that deletes more data than available, then a
/// recovered full result.
class _Case7Provider extends _FakeProvider {
  _Case7Provider(this.lastResultIds, this.released, this.recoveredResultProvided)
      : super(<String>['class']);
  final List<String?> lastResultIds;
  final List<String?> released;
  final Barrier recoveredResultProvided;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    lastResultIds.add(lastResultId);
    if (lastResultIds.length == 1) {
      return SemanticTokens(<int>[0, 0, 1, 0, 0], 'full');
    }
    if (lastResultIds.length == 2) {
      return SemanticTokensEdits(<Object?>[
        _SemanticTokensEdit(0, 6)
      ], 'invalid-edit');
    }
    if (lastResultIds.length == 3) {
      recoveredResultProvided.open();
      return SemanticTokens(<int>[0, 0, 1, 0, 0], 'recovered-full');
    }
    throw StateError('Unexpected call');
  }

  @override
  void releaseDocumentSemanticTokens(String resultId) => released.add(resultId);
}

/// Case 8: invalid edits without a previous result must not be retried.
class _Case8Provider extends _FakeProvider {
  _Case8Provider(this.released, this.resultProvided) : super(<String>['class']);
  final List<String?> released;
  final Barrier resultProvided;
  int requestCount = 0;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    requestCount++;
    resultProvided.open();
    return SemanticTokensEdits(<Object?>[
      _SemanticTokensEdit(0, 1)
    ], 'invalid-edit');
  }

  @override
  void releaseDocumentSemanticTokens(String resultId) => released.add(resultId);
}

/// Case 9: provider onDidChange while a request is running.
class _Case9Provider extends _FakeProvider {
  _Case9Provider() : super(<String>['class']);
  final Emitter<void> _emitter = Emitter<void>();
  Event<void> get onDidChange => _emitter.event;
  int requestCount = 0;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    requestCount++;
    if (requestCount == 1) {
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      _emitter.fire(null);
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      return null;
    }
    return null;
  }
}

/// Case 10: two providers on the same language.
class _Case10Provider extends _FakeProvider {
  _Case10Provider(List<String> legend, this.returnsTokens) : super(legend);
  final bool returnsTokens;
  int callCount = 0;

  @override
  Future<Object?> provideDocumentSemanticTokens(
      Object model, String? lastResultId, CancellationToken token) async {
    callCount++;
    if (!returnsTokens) return null;
    // For a secondary request return a different value.
    if (lastResultId != null) {
      return SemanticTokens(<int>[2, 1, 1, 1, 1, 0, 2, 1, 1, 1]);
    }
    return SemanticTokens(<int>[0, 1, 1, 1, 1, 0, 2, 1, 1, 1], '1');
  }
}

// ---------------------------------------------------------------------------
// Official scenarios (1:1 test bodies, driven by FakeAsync).
// ---------------------------------------------------------------------------

/// 'theme listeners do not grow with semantic coloring models'
List<Object?> _runCase0() {
  final List<Object?> observed = <Object?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    final List<TextModel> models = <TextModel>[
      for (int i = 0; i < 20; i++) h.createModel('Hello world', null)
    ];
    final int afterAddingModels = h.theme.onThemeChangeListenerCount;

    h.theme.setTheme(_Theme(null, <String, String>{}, ColorScheme.dark, false));
    final int afterDisabling = h.theme.onThemeChangeListenerCount;
    h.theme.setTheme(_Theme(null, <String, String>{}, ColorScheme.dark, true));
    final int afterEnabling = h.theme.onThemeChangeListenerCount;

    for (final TextModel model in models) {
      model.dispose();
    }

    observed.add(<String, Object?>{
      'afterAddingModels': afterAddingModels,
      'afterDisabling': afterDisabling,
      'afterEnabling': afterEnabling,
      'afterRemovingModels': h.theme.onThemeChangeListenerCount,
    });
  });
  return h.normalizeObserved(observed);
}

/// 'theme changes clear semantic tokens and refetch with the new styling'
List<Object?> _runCase1() {
  final List<Object?> observed = <Object?>[];
  final List<String?> lastResultIds = <String?>[];
  final List<String?> released = <String?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.theme.setTheme(_Theme(1, <String, String>{}, ColorScheme.dark, true));
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));
    h.features.documentSemanticTokensProvider
        .register('testMode', _SimpleProvider(lastResultIds, released));
    final TextModel model =
        h.createModel('Hello world', h.language.createById('testMode'));
    model.onBeforeAttached();
    async.elapse(const Duration(milliseconds: 1000));
    async.flushMicrotasks();
    final int initialForeground =
        model.tokenization.getLineTokens(1).getForeground(0);

    h.theme.setTheme(_Theme(2, <String, String>{}, ColorScheme.dark, true));
    final bool clearedImmediately =
        !model.tokenization.hasCompleteSemanticTokens();
    async.elapse(const Duration(milliseconds: 1000));
    async.flushMicrotasks();

    observed.add(<String, Object?>{
      'initialForeground': initialForeground,
      'clearedImmediately': clearedImmediately,
      'updatedForeground':
          model.tokenization.getLineTokens(1).getForeground(0),
      'lastResultIds': lastResultIds,
      'releasedResultIds': released,
    });
  });
  return h.normalizeObserved(observed);
}

/// 'theme changes do not register models disposed by token listeners'
List<Object?> _runCase2() {
  final List<Object?> observed = <Object?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    final TextModel firstModel = h.createModel('First model', null);
    final TextModel secondModel = h.createModel('Second model', null);
    final int base = secondModel.onDidChangeContentRegistrationCountForTest;
    firstModel
        .onDidChangeTokens((Map<String, dynamic> _) => secondModel.dispose());

    h.theme.setTheme(_Theme(null, <String, String>{}, ColorScheme.light, true));

    observed.add(
        secondModel.onDidChangeContentRegistrationCountForTest - base);
  });
  return h.normalizeObserved(observed);
}

/// 'theme changes continue refreshing models after a provider release error'
List<Object?> _runCase3() {
  final List<Object?> observed = <Object?>[];
  final List<String> requests = <String>[];
  final List<String> reportedErrors = <String>[];
  final _Harness h = _Harness();
  final _ReleaseError releaseError =
      _ReleaseError('Failed to release semantic tokens');
  String? throwForResultId;
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));
    h.features.documentSemanticTokensProvider.register(
        'testMode',
        _IdProvider(requests, (String resultId) {
          if (resultId == throwForResultId) {
            throwForResultId = null;
            throw releaseError;
          }
        }));
    final TextModel firstModel =
        h.createModel('First model', h.language.createById('testMode'));
    final TextModel secondModel =
        h.createModel('Second model', h.language.createById('testMode'));
    firstModel.onBeforeAttached();
    secondModel.onBeforeAttached();
    async.elapse(const Duration(milliseconds: 1000));
    async.flushMicrotasks();

    final void Function(Object?) originalErrorHandler =
        errorHandler.getUnexpectedErrorHandler();
    setUnexpectedErrorHandler(
        (Object? error) => reportedErrors.add(_errorMessage(error)));
    try {
      throwForResultId = firstModel.id;
      h.theme.setTheme(
          _Theme(null, <String, String>{}, ColorScheme.light, true));
      async.elapse(const Duration(milliseconds: 1000));
      async.flushMicrotasks();

      observed.add(<String, Object?>{
        'requests': requests,
        'reportedErrors': reportedErrors,
      });
    } finally {
      setUnexpectedErrorHandler(originalErrorHandler);
    }
  });
  return h.normalizeObserved(observed);
}

/// 'enabling semantic coloring through a theme immediately fetches only
/// attached models'
List<Object?> _runCase4() {
  final List<Object?> observed = <Object?>[];
  final List<String> requestedModelIds = <String>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.theme.setTheme(_Theme(null, <String, String>{}, ColorScheme.dark, false));
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));

    final _IdProvider provider =
        _IdProvider(requestedModelIds, (String _) {});
    h.features.documentSemanticTokensProvider.register('testMode', provider);
    final TextModel visibleModel =
        h.createModel('Hello world', h.language.createById('testMode'));
    h.createModel('Hidden model', h.language.createById('testMode'));
    visibleModel.onBeforeAttached();

    h.theme.setTheme(_Theme(null, <String, String>{}, ColorScheme.dark, true));
    async.elapse(const Duration(milliseconds: 1));
    async.flushMicrotasks();
    final int immediatelyRequested = requestedModelIds.length;
    async.elapse(const Duration(milliseconds: 1000));
    async.flushMicrotasks();

    observed.add(<String, Object?>{
      'immediatelyRequested': immediatelyRequested,
      'requestedModelIds': requestedModelIds,
    });
  });
  return h.normalizeObserved(observed);
}

/// 'DocumentSemanticTokens should be fetched when the result is empty if there
/// are pending changes'
List<Object?> _runCase5() {
  final List<Object?> observed = <Object?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));

    final Barrier inFirstCall = Barrier();
    final Barrier delayFirstResult = Barrier();
    final Barrier secondResultProvided = Barrier();
    final _Case5Provider provider =
        _Case5Provider(inFirstCall, delayFirstResult, secondResultProvided);
    h.features.documentSemanticTokensProvider.register('testMode', provider);

    final TextModel textModel =
        h.createModel('Hello world', h.language.createById('testMode'));
    textModel.onBeforeAttached();

    // wait for the provider to be called
    async.elapse(const Duration(milliseconds: 1));
    async.flushMicrotasks();

    // the provider is now in the provide call; change the text buffer while the
    // provider is running
    textModel.applyEditsWithResult(<Object?>[
      ISingleEditOperation(Range(1, 1, 1, 1), 'x')
    ]);

    // let the provider finish its first result
    delayFirstResult.open();

    // the provider must be called again, even if it returns null
    async.elapse(const Duration(seconds: 5));
    async.flushMicrotasks();

    observed.addAll(provider.observed);
    observed.add(provider.callCount);
  });
  return h.normalizeObserved(observed);
}

/// 'issue #149412: VS Code hangs when bad semantic token data is received'
List<Object?> _runCase6() {
  final List<Object?> observed = <Object?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));

    final _Case6Provider provider = _Case6Provider();
    h.features.documentSemanticTokensProvider.register('testMode', provider);

    final TextModel textModel =
        h.createModel('', h.language.createById('testMode'));
    final List<String?> lastResultIdsAtEvents = <String?>[];
    textModel.onDidChangeTokens((Map<String, dynamic> _) {
      lastResultIdsAtEvents.add(provider.lastResultId);
    });
    textModel.onBeforeAttached();

    // wait for the semantic tokens to be fetched
    async.elapse(const Duration(milliseconds: 1));
    async.flushMicrotasks();
    if (lastResultIdsAtEvents.isEmpty) {
      fail('case6: first onDidChangeTokens did not fire');
    }

    // edit the text
    textModel.applyEditsWithResult(<Object?>[
      ISingleEditOperation(Range(1, 1, 1, 1), 'foo')
    ]);

    // wait for the semantic tokens to be fetched again
    async.elapse(const Duration(milliseconds: 1000));
    async.flushMicrotasks();
    if (lastResultIdsAtEvents.length < 2) {
      fail('case6: second onDidChangeTokens did not fire');
    }

    observed.add(lastResultIdsAtEvents[0]);
    observed.add(lastResultIdsAtEvents[1]);
  });
  return h.normalizeObserved(observed);
}

/// 'issue #322571: semantic token edits cannot delete more data than the
/// previous result contains'
List<Object?> _runCase7() {
  final List<Object?> observed = <Object?>[];
  final List<String?> lastResultIds = <String?>[];
  final List<String?> releasedResultIds = <String?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));

    final Barrier recoveredResultProvided = Barrier();
    final _Case7Provider provider = _Case7Provider(
        lastResultIds, releasedResultIds, recoveredResultProvided);
    h.features.documentSemanticTokensProvider.register('testMode', provider);

    final TextModel textModel =
        h.createModel('a', h.language.createById('testMode'));
    textModel.onBeforeAttached();

    async.elapse(const Duration(milliseconds: 1));
    async.flushMicrotasks();
    textModel.applyEditsWithResult(<Object?>[
      ISingleEditOperation(Range(1, 1, 1, 1), 'b')
    ]);
    async.elapse(const Duration(milliseconds: 1000));
    async.flushMicrotasks();
    if (!recoveredResultProvided.isOpen()) {
      fail('case7: recovered result was not provided');
    }

    observed.add(<String, Object?>{
      'lastResultIds': lastResultIds,
      'releasedResultIds': releasedResultIds,
    });
  });
  return h.normalizeObserved(observed);
}

/// 'invalid semantic token edits without a previous result are not retried'
List<Object?> _runCase8() {
  final List<Object?> observed = <Object?>[];
  final List<String?> releasedResultIds = <String?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));

    final Barrier resultProvided = Barrier();
    final _Case8Provider provider =
        _Case8Provider(releasedResultIds, resultProvided);
    h.features.documentSemanticTokensProvider.register('testMode', provider);

    final TextModel textModel =
        h.createModel('a', h.language.createById('testMode'));
    textModel.onBeforeAttached();

    async.elapse(const Duration(milliseconds: 1));
    async.flushMicrotasks();
    if (!resultProvided.isOpen()) {
      fail('case8: provider was not called');
    }
    async.elapse(const Duration(milliseconds: 1000));
    async.flushMicrotasks();

    observed.add(<String, Object?>{
      'requestCount': provider.requestCount,
      'releasedResultIds': releasedResultIds,
    });
  });
  return h.normalizeObserved(observed);
}

/// 'issue #161573: onDidChangeSemanticTokens doesn't consistently trigger
/// provideDocumentSemanticTokens'
List<Object?> _runCase9() {
  final List<Object?> observed = <Object?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode'));

    final _Case9Provider provider = _Case9Provider();
    h.features.documentSemanticTokensProvider.register('testMode', provider);

    final TextModel textModel =
        h.createModel('', h.language.createById('testMode'));
    textModel.onBeforeAttached();

    async.elapse(const Duration(seconds: 5));
    async.flushMicrotasks();

    observed.add(provider.requestCount);
  });
  return h.normalizeObserved(observed);
}

/// 'DocumentSemanticTokens should be pick the token provider with actual items'
List<Object?> _runCase10() {
  final List<Object?> observed = <Object?>[];
  final _Harness h = _Harness();
  FakeAsync().run((FakeAsync async) {
    h.setup();
    h.feature();
    h.language.registerLanguage(ILanguageExtensionPoint(id: 'testMode2'));

    final _Case10Provider first =
        _Case10Provider(<String>['class1'], true);
    final _Case10Provider second =
        _Case10Provider(<String>['class2'], false);
    h.features.documentSemanticTokensProvider.register('testMode2', first);
    h.features.documentSemanticTokensProvider.register('testMode2', second);

    final TextModel textModel =
        h.createModel('Hello world 2', h.language.createById('testMode2'));

    DocumentSemanticTokensResult? result;
    Object? firstResult;
    getDocumentSemanticTokens(
      h.features.documentSemanticTokensProvider,
      textModel as ILanguageFeatureModel,
      null,
      null,
      CancellationToken.none,
    ).then((DocumentSemanticTokensResult? r) {
      result = r;
      firstResult = r;
    });
    async.flushMicrotasks();
    if (firstResult == null) {
      fail('case10: first getDocumentSemanticTokens did not complete');
    }
    final DocumentSemanticTokensResult result1 = result!;
    final SemanticTokens tokens1 = result1.tokens as SemanticTokens;
    observed.add(firstResult != null);
    observed.add(result1.tokens != null);
    observed.add(isSemanticTokens(result1.tokens));
    observed.add(tokens1.resultId == null ? false : tokens1.resultId);
    observed.add(tokens1.data);
    observed.add(first.callCount + second.callCount);
    observed.add(<String, Object?>{
      'tokenTypes': result1.provider.getLegend().tokenTypes,
      'tokenModifiers': result1.provider.getLegend().tokenModifiers,
    });

    // Make a second request. Make sure we get the secondary value.
    DocumentSemanticTokensResult? result2;
    Object? secondResult;
    getDocumentSemanticTokens(
      h.features.documentSemanticTokensProvider,
      textModel as ILanguageFeatureModel,
      result1.provider,
      tokens1.resultId,
      CancellationToken.none,
    ).then((DocumentSemanticTokensResult? r) {
      result2 = r;
      secondResult = r;
    });
    async.flushMicrotasks();
    if (secondResult == null) {
      fail('case10: second getDocumentSemanticTokens did not complete');
    }
    final DocumentSemanticTokensResult r2 = result2!;
    final SemanticTokens tokens2 = r2.tokens as SemanticTokens;
    observed.add(secondResult != null);
    observed.add(r2.tokens != null);
    observed.add(isSemanticTokens(r2.tokens));
    observed.add(tokens2.resultId == null);
    observed.add(tokens2.data);
    observed.add(first.callCount + second.callCount);
    observed.add(<String, Object?>{
      'tokenTypes': r2.provider.getLegend().tokenTypes,
      'tokenModifiers': r2.provider.getLegend().tokenModifiers,
    });
  });
  return h.normalizeObserved(observed);
}

List<Object?> _runCase(int index) {
  switch (index) {
    case 0:
      return _runCase0();
    case 1:
      return _runCase1();
    case 2:
      return _runCase2();
    case 3:
      return _runCase3();
    case 4:
      return _runCase4();
    case 5:
      return _runCase5();
    case 6:
      return _runCase6();
    case 7:
      return _runCase7();
    case 8:
      return _runCase8();
    case 9:
      return _runCase9();
    case 10:
      return _runCase10();
    default:
      fail('batch868: unknown case index $index');
  }
}

// ---------------------------------------------------------------------------
// Mirror cross-check + truth replay.
// ---------------------------------------------------------------------------
List<Object?> _recordedAssertions(Map<String, Object?> c) =>
    ((c['observed'] as Map)['assertions'] as List<Object?>);

void _verifyMirror(int index, Map<String, Object?> c, String name) {
  final DocumentSemanticTokensCase mirror =
      documentSemanticTokensTestCases[index];
  expect(mirror.name, name, reason: 'mirror name[$index]');
  expect(mirror.skipped, c['skipped'], reason: 'mirror skipped[$index]');
  final List<Object?> recorded = _recordedAssertions(c);
  expect(mirror.assertions.length, recorded.length,
      reason: 'mirror assertion count[$index]');
  for (int k = 0; k < recorded.length; k++) {
    final Map<String, Object?> a =
        (recorded[k] as Map).cast<String, Object?>();
    final DocumentSemanticTokensAssertion m = mirror.assertions[k];
    expect(m.type, a['type'], reason: 'mirror type[$index][$k]');
    expect(_deepEquals(m.actual, a['actual']), true,
        reason: 'mirror actual[$index][$k]');
    expect(_deepEquals(m.expected, a['expected']), true,
        reason: 'mirror expected[$index][$k]');
    expect(m.message, a['message'], reason: 'mirror message[$index][$k]');
    if (a['type'] != 'ok') {
      expect(_deepEquals(a['actual'], a['expected']), true,
          reason: 'recorded actual != expected [$index][$k]');
    }
  }
}

void main() {
  final List<int> truthBytes =
      base64.decode(_truthB64.replaceAll(RegExp(r'\s'), ''));
  final Map<String, Object?> truth =
      jsonDecode(utf8.decode(truthBytes)) as Map<String, Object?>;
  final List<Object?> cases = truth['cases'] as List<Object?>;

  group('batch868 documentSemanticTokens (real port replay)', () {
    for (int i = 0; i < cases.length; i++) {
      final Map<String, Object?> c = (cases[i] as Map).cast<String, Object?>();
      final String name = c['name'] as String;
      if (c['skipped'] == true) {
        test(name, () {}, skip: 'upstream test.skip');
        continue;
      }
      test(name, () {
        _verifyMirror(i, c, name);
        final List<Object?> observed = _runCase(i);
        final List<Object?> recorded = _recordedAssertions(c);
        expect(observed.length, recorded.length,
            reason: 'observed assertion count [$name]');
        for (int k = 0; k < recorded.length; k++) {
          final Map<String, Object?> a =
              (recorded[k] as Map).cast<String, Object?>();
          if (!_deepEquals(observed[k], a['actual'])) {
            fail('[$name] assertion[$k] ${a['type']}\n'
                '  recorded actual: ${jsonEncode(a['actual'])}\n'
                '  observed       : ${jsonEncode(observed[k])}');
          }
        }
        print('batch868 [$i] $name: ${observed.length} assertions '
            '(truth md5 $_truthMd5)');
      });
    }
  });
}

// ---------------------------------------------------------------------------
// Deep comparison helpers.
// ---------------------------------------------------------------------------
bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return a == b;
  if (a is num && b is num) return a == b;
  if (a is bool || b is bool || a is String || b is String) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final Object? key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}
