// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/contrib/linked_editing/test/browser/
// linkedEditing.test.ts @bfbf12b (batch851, record-replay).
// Do not edit by hand - regenerate with tool/ts2dart/_gen_batch851.py.
//
// The official 42 test cases were executed against the REAL TypeScript
// LinkedEditingContribution + REAL TestCodeEditor (no View) + REAL commands +
// REAL TextModel; every operation was wrapped and each observed
// text/versionId/selection/decoration state plus the official final
// `assert.strictEqual` was recorded into `_truthJson`.
//
// This file recreates the official fixture (languageId
// 'linkedEditingTestLangage' + wordPattern /[a-zA-Z]+/, URI
// test:somefile.ttt, provider over the real model, editor option
// linkedEditing=true, debounce 0), then drives the REAL ported
// LinkedEditingContribution + TextModel + LanguageFeaturesService /
// LanguageFeatureRegistry / LanguageFeatureDebounceService +
// LanguageConfigurationRegistry in the recorded order, comparing every
// recorded state. No expectation is hard-coded below.
//
// The fake editor reproduces the editor surface used by the contribution and
// the official command semantics (type/paste/deleteLeft/deleteWordLeft/
// deleteAllLeft/undo/redo) on top of the real TextModel undo-redo stack.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/core/word_helper.dart'
    show USUAL_WORD_SEPARATORS;
import 'package:semi_design_flutter/src/monaco/editor/common/cursor_common.dart'
    show EditOperationType;
import 'package:semi_design_flutter/src/monaco/editor/common/cursor/cursor_type_edit_operations.dart'
    show getTypingOperation, shouldPushStackElementBetween;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show LinkedEditingRangeProvider, LinkedEditingRanges;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/model.dart'
    show FindMatch, TrackedRangeStickiness;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IModelDeltaDecoration, IModelDecorationOptions, TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/services/language_feature_debounce.dart'
    show
        IDebounceEnvironmentService,
        IDebounceLogService,
        LanguageFeatureDebounceService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/language_features_service.dart'
    show LanguageFeaturesService;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources, TextModelEditSource;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/contrib/linked_editing/browser/linked_editing.dart'
    show LinkedEditingContribution;
import 'package:semi_design_flutter/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

// ===========================================================================
// Recorded truth (tool/ts2dart/_batch851_truth.cjs).
// ===========================================================================
const String _truthJson = r'''{"source":"linkedEditing.test.ts","cases":[{"name":"Simple insert - initial","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<iooo></iooo>","expected":"<iooo></iooo>","state":{"text":"<iooo></iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]}}},{"name":"Simple insert - middle","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":3,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,3,1,3]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<oioo></oioo>","expected":"<oioo></oioo>","state":{"text":"<oioo></oioo>","versionId":3,"selections":[[1,4,1,4]],"decorations":[[1,2,1,6],[1,9,1,13]]}}},{"name":"Simple insert - end","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<oooi></oooi>","expected":"<oooi></oooi>","state":{"text":"<oooi></oooi>","versionId":3,"selections":[[1,6,1,6]],"decorations":[[1,2,1,6],[1,9,1,13]]}}},{"name":"Simple insert end - initial","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":8,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,8,1,8]],"decorations":[[1,8,1,11],[1,2,1,5]]}],"final":{"actual":"<iooo></iooo>","expected":"<iooo></iooo>","state":{"text":"<iooo></iooo>","versionId":3,"selections":[[1,10,1,10]],"decorations":[[1,9,1,13],[1,2,1,6]]}}},{"name":"Simple insert end - middle","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":9,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,9,1,9]],"decorations":[[1,8,1,11],[1,2,1,5]]}],"final":{"actual":"<oioo></oioo>","expected":"<oioo></oioo>","state":{"text":"<oioo></oioo>","versionId":3,"selections":[[1,11,1,11]],"decorations":[[1,9,1,13],[1,2,1,6]]}}},{"name":"Simple insert end - end","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":11,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,11,1,11]],"decorations":[[1,8,1,11],[1,2,1,5]]}],"final":{"actual":"<oooi></oooi>","expected":"<oooi></oooi>","state":{"text":"<oooi></oooi>","versionId":3,"selections":[[1,13,1,13]],"decorations":[[1,9,1,13],[1,2,1,6]]}}},{"name":"Simple insert - out of boundary","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":1,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]}],"final":{"actual":"i<ooo></ooo>","expected":"i<ooo></ooo>","state":{"text":"i<ooo></ooo>","versionId":2,"selections":[[1,2,1,2]],"decorations":[[1,1,1,2]]}}},{"name":"Simple insert - out of boundary 2","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":6,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,6,1,6]],"decorations":[]}],"final":{"actual":"<ooo>i</ooo>","expected":"<ooo>i</ooo>","state":{"text":"<ooo>i</ooo>","versionId":2,"selections":[[1,7,1,7]],"decorations":[[1,6,1,7]]}}},{"name":"Simple insert - out of boundary 3","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":7,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,7,1,7]],"decorations":[]}],"final":{"actual":"<ooo><i/ooo>","expected":"<ooo><i/ooo>","state":{"text":"<ooo><i/ooo>","versionId":2,"selections":[[1,8,1,8]],"decorations":[[1,7,1,8]]}}},{"name":"Simple insert - out of boundary 4","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":12,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,12,1,12]],"decorations":[]}],"final":{"actual":"<ooo></ooo>i","expected":"<ooo></ooo>i","state":{"text":"<ooo></ooo>i","versionId":2,"selections":[[1,13,1,13]],"decorations":[[1,12,1,13]]}}},{"name":"Continuous insert","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<iooo></iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]}],"final":{"actual":"<iiooo></iiooo>","expected":"<iiooo></iiooo>","state":{"text":"<iiooo></iiooo>","versionId":5,"selections":[[1,4,1,4]],"decorations":[[1,2,1,7],[1,10,1,15]]}}},{"name":"Quick inserts with a range update before synchronization","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":false},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"j"},"awaited":false},{"op":"updateRanges","pending":null,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"k"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<iooo></ooo>","versionId":2,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,12]]},{"text":"<ijooo></ooo>","versionId":3,"selections":[[1,4,1,4]],"decorations":[[1,2,1,7],[1,10,1,13]]},{"text":"<ijooo></ijooo>","versionId":4,"selections":[[1,4,1,4]],"decorations":[[1,2,1,7],[1,10,1,15]]}],"final":{"actual":"<ijkooo></ijkooo>","expected":"<ijkooo></ijkooo>","state":{"text":"<ijkooo></ijkooo>","versionId":6,"selections":[[1,5,1,5]],"decorations":[[1,2,1,8],[1,11,1,17]]}}},{"name":"Quick inserts in closing tag with a range update before synchronization","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":8,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":false},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"j"},"awaited":false},{"op":"updateRanges","pending":null,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"k"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,8,1,8]],"decorations":[[1,8,1,11],[1,2,1,5]]},{"text":"<ooo></iooo>","versionId":2,"selections":[[1,9,1,9]],"decorations":[[1,8,1,12],[1,2,1,5]]},{"text":"<ooo></ijooo>","versionId":3,"selections":[[1,10,1,10]],"decorations":[[1,8,1,13],[1,2,1,5]]},{"text":"<ijooo></ijooo>","versionId":4,"selections":[[1,12,1,12]],"decorations":[[1,10,1,15],[1,2,1,7]]}],"final":{"actual":"<ijkooo></ijkooo>","expected":"<ijkooo></ijkooo>","state":{"text":"<ijkooo></ijkooo>","versionId":6,"selections":[[1,14,1,14]],"decorations":[[1,11,1,17],[1,2,1,8]]}}},{"name":"Insert - move - insert","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true},{"op":"setPosition","lineNumber":1,"column":4,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<iooo></iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]},{"text":"<iooo></iooo>","versionId":3,"selections":[[1,4,1,4]],"decorations":[[1,2,1,6],[1,9,1,13]]}],"final":{"actual":"<ioioo></ioioo>","expected":"<ioioo></ioioo>","state":{"text":"<ioioo></ioioo>","versionId":5,"selections":[[1,5,1,5]],"decorations":[[1,2,1,7],[1,10,1,15]]}}},{"name":"Insert - move - insert outside region","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true},{"op":"setPosition","lineNumber":1,"column":7,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<iooo></iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]},{"text":"<iooo></iooo>","versionId":3,"selections":[[1,7,1,7]],"decorations":[]}],"final":{"actual":"<iooo>i</iooo>","expected":"<iooo>i</iooo>","state":{"text":"<iooo>i</iooo>","versionId":4,"selections":[[1,8,1,8]],"decorations":[[1,7,1,8]]}}},{"name":"Edits outside the reference range refresh linked editing","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"executeEdits","edits":[{"range":[1,8,1,11],"text":"other"}],"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo></other>","versionId":2,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5]]}],"final":{"actual":"<iooo></other>","expected":"<iooo></other>","state":{"text":"<iooo></other>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6]]}}},{"name":"Selection insert - simple","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"setSelection","range":[1,2,1,3],"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,3]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<ioo></ioo>","expected":"<ioo></ioo>","state":{"text":"<ioo></ioo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,5],[1,8,1,11]]}}},{"name":"Selection insert - whole","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"setSelection","range":[1,2,1,5],"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<i></i>","expected":"<i></i>","state":{"text":"<i></i>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,3],[1,6,1,7]]}}},{"name":"Selection insert - across boundary","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"setSelection","range":[1,1,1,3],"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,3]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"ioo></oo>","expected":"ioo></oo>","state":{"text":"ioo></oo>","versionId":3,"selections":[[1,2,1,2]],"decorations":[[1,1,1,4]]}}},{"name":"Breakout - type space","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":" "},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<ooo ></ooo>","expected":"<ooo ></ooo>","state":{"text":"<ooo ></ooo>","versionId":2,"selections":[[1,6,1,6]],"decorations":[]}}},{"name":"Breakout - type space then undo","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":" "},"awaited":true},{"op":"runCommand","commandId":"undo","pending":null}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo ></ooo>","versionId":2,"selections":[[1,6,1,6]],"decorations":[]}],"final":{"actual":"<ooo></ooo>","expected":"<ooo></ooo>","state":{"text":"<ooo></ooo>","versionId":3,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}}},{"name":"Breakout - type space in middle","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":4,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":" "},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,4,1,4]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<oo o></ooo>","expected":"<oo o></ooo>","state":{"text":"<oo o></ooo>","versionId":2,"selections":[[1,5,1,5]],"decorations":[[1,5,1,6]]}}},{"name":"Breakout - paste content starting with space","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"paste","payload":{"text":" i=\"i\""},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<ooo i=\"i\"></ooo>","expected":"<ooo i=\"i\"></ooo>","state":{"text":"<ooo i=\"i\"></ooo>","versionId":2,"selections":[[1,11,1,11]],"decorations":[]}}},{"name":"Breakout - paste content starting with space then undo","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"paste","payload":{"text":" i=\"i\""},"awaited":true},{"op":"runCommand","commandId":"undo","pending":null}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo i=\"i\"></ooo>","versionId":2,"selections":[[1,11,1,11]],"decorations":[]}],"final":{"actual":"<ooo></ooo>","expected":"<ooo></ooo>","state":{"text":"<ooo></ooo>","versionId":3,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}}},{"name":"Breakout - paste content starting with space in middle","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":4,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"paste","payload":{"text":" i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,4,1,4]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<oo io></ooo>","expected":"<oo io></ooo>","state":{"text":"<oo io></ooo>","versionId":2,"selections":[[1,6,1,6]],"decorations":[[1,5,1,7]]}}},{"name":"Breakout with stop pattern - insert","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":"[a-yA-Y]+","ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<iooo></iooo>","expected":"<iooo></iooo>","state":{"text":"<iooo></iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]}}},{"name":"Breakout with stop pattern - insert stop char","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":"[a-yA-Y]+","ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"z"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<zooo></ooo>","expected":"<zooo></ooo>","state":{"text":"<zooo></ooo>","versionId":2,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6]]}}},{"name":"Breakout with stop pattern - paste char","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":"[a-yA-Y]+","ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"paste","payload":{"text":"z"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<zooo></ooo>","expected":"<zooo></ooo>","state":{"text":"<zooo></ooo>","versionId":2,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6]]}}},{"name":"Breakout with stop pattern - paste string","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":"[a-yA-Y]+","ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"paste","payload":{"text":"zo"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<zoooo></ooo>","expected":"<zoooo></ooo>","state":{"text":"<zoooo></ooo>","versionId":2,"selections":[[1,4,1,4]],"decorations":[[1,2,1,7]]}}},{"name":"Breakout with stop pattern - insert at end","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":"[a-yA-Y]+","ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"z"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<oooz></ooo>","expected":"<oooz></ooo>","state":{"text":"<oooz></ooo>","versionId":2,"selections":[[1,6,1,6]],"decorations":[[1,2,1,6]]}}},{"name":"Breakout with stop pattern - insert stop char, respos","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":"[a-eA-E]+","ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<iooo></ooo>","expected":"<iooo></ooo>","state":{"text":"<iooo></ooo>","versionId":2,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6]]}}},{"name":"Delete - left char","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteLeft","payload":{},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<oo></oo>","expected":"<oo></oo>","state":{"text":"<oo></oo>","versionId":3,"selections":[[1,4,1,4]],"decorations":[[1,2,1,4],[1,7,1,9]]}}},{"name":"Quick deletes with a range update before synchronization","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteLeft","payload":{},"awaited":false},{"op":"trigger","source":"keyboard","handlerId":"deleteLeft","payload":{},"awaited":false},{"op":"updateRanges","pending":null,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteLeft","payload":{},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<oo></ooo>","versionId":2,"selections":[[1,4,1,4]],"decorations":[[1,2,1,4],[1,7,1,10]]},{"text":"<o></ooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,3],[1,6,1,9]]},{"text":"<o></o>","versionId":4,"selections":[[1,3,1,3]],"decorations":[[1,2,1,3],[1,6,1,7]]}],"final":{"actual":"<></>","expected":"<></>","state":{"text":"<></>","versionId":6,"selections":[[1,2,1,2]],"decorations":[]}}},{"name":"Delete - left char then undo","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteLeft","payload":{},"awaited":true},{"op":"runCommand","commandId":"undo","pending":null}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<oo></oo>","versionId":3,"selections":[[1,4,1,4]],"decorations":[[1,2,1,4],[1,7,1,9]]}],"final":{"actual":"<ooo></ooo>","expected":"<ooo></ooo>","state":{"text":"<ooo></ooo>","versionId":4,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}}},{"name":"Delete - left word","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteWordLeft","payload":{},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<></>","expected":"<></>","state":{"text":"<></>","versionId":3,"selections":[[1,2,1,2]],"decorations":[]}}},{"name":"Delete - left word then undo","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteWordLeft","payload":{},"awaited":true},{"op":"runCommand","commandId":"undo","pending":null,"awaited":true},{"op":"runCommand","commandId":"undo","pending":null}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<></>","versionId":3,"selections":[[1,2,1,2]],"decorations":[[1,2,1,2],[1,5,1,5]]},{"text":"<ooo></ooo>","versionId":4,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<ooo></ooo>","expected":"<ooo></ooo>","state":{"text":"<ooo></ooo>","versionId":4,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]}}},{"name":"Delete - left all then undo twice","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteAllLeft","payload":{},"awaited":true},{"op":"runCommand","commandId":"undo","pending":null,"awaited":true},{"op":"runCommand","commandId":"undo","pending":null}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"></>","versionId":3,"selections":[[1,1,1,1]],"decorations":[[1,1,1,1],[1,4,1,4]]},{"text":"<ooo></ooo>","versionId":4,"selections":[[1,5,1,5]],"decorations":[[1,1,1,5],[1,8,1,11]]}],"final":{"actual":"<ooo></ooo>","expected":"<ooo></ooo>","state":{"text":"<ooo></ooo>","versionId":4,"selections":[[1,5,1,5]],"decorations":[]}}},{"name":"Delete - selection","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":5,"awaited":true},{"op":"setSelection","range":[1,2,1,3],"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteLeft","payload":{},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,5,1,5]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,3]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<oo></oo>","expected":"<oo></oo>","state":{"text":"<oo></oo>","versionId":3,"selections":[[1,2,1,2]],"decorations":[[1,2,1,4],[1,7,1,9]]}}},{"name":"Delete - selection across boundary","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":3,"awaited":true},{"op":"setSelection","range":[1,1,1,3],"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"deleteLeft","payload":{},"awaited":true}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,3,1,3]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,3]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"oo></oo>","expected":"oo></oo>","state":{"text":"oo></oo>","versionId":3,"selections":[[1,1,1,1]],"decorations":[[1,1,1,3],[1,6,1,8]]}}},{"name":"Undo/redo - simple undo","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true},{"op":"runCommand","commandId":"undo","pending":null,"awaited":true},{"op":"runCommand","commandId":"undo","pending":null}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<iooo></iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]},{"text":"<ooo></ooo>","versionId":4,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<ooo></ooo>","expected":"<ooo></ooo>","state":{"text":"<ooo></ooo>","versionId":4,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}}},{"name":"Undo/redo - simple undo/redo","initialState":{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true},{"op":"runCommand","commandId":"undo","pending":null,"awaited":true},{"op":"runCommand","commandId":"redo","pending":null}],"states":[{"text":"<ooo></ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo></ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]},{"text":"<iooo></iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]},{"text":"<ooo></ooo>","versionId":4,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[1,8,1,11]]}],"final":{"actual":"<iooo></iooo>","expected":"<iooo></iooo>","state":{"text":"<iooo></iooo>","versionId":5,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[1,9,1,13]]}}},{"name":"Multiline insert","initialState":{"text":"<ooo>\n</ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},"responseWordPattern":null,"ops":[{"op":"setPosition","lineNumber":1,"column":2,"awaited":true},{"op":"trigger","source":"keyboard","handlerId":"type","payload":{"text":"i"},"awaited":true}],"states":[{"text":"<ooo>\n</ooo>","versionId":1,"selections":[[1,1,1,1]],"decorations":[]},{"text":"<ooo>\n</ooo>","versionId":1,"selections":[[1,2,1,2]],"decorations":[[1,2,1,5],[2,3,2,6]]}],"final":{"actual":"<iooo>\n</iooo>","expected":"<iooo>\n</iooo>","state":{"text":"<iooo>\n</iooo>","versionId":3,"selections":[[1,3,1,3]],"decorations":[[1,2,1,6],[2,3,2,7]]}}}]}''';
final Map<String, Object?> _truth =
    (jsonDecode(_truthJson) as Map).cast<String, Object?>();

void main() {
  for (final Object? rawCase in (_truth['cases'] as List)) {
    final Map<String, Object?> c = (rawCase as Map).cast<String, Object?>();
    test(c['name'] as String, () => _runCase(c));
  }
}

Future<void> _runCase(Map<String, Object?> c) async {
  final Map<String, Object?> initialState =
      (c['initialState'] as Map).cast<String, Object?>();
  final List<Object?> ops = (c['ops'] as List).cast<Object?>();
  final List<Object?> states = (c['states'] as List).cast<Object?>();
  final Map<String, Object?> finalRecord =
      (c['final'] as Map).cast<String, Object?>();
  final String? patternSource = c['responseWordPattern'] as String?;

  final String text = initialState['text'] as String;
  final RegExp? wordPattern =
      patternSource == null ? null : RegExp(patternSource);

  final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry();
  final _TestLanguageConfigurationService langConfigService =
      _TestLanguageConfigurationService(registry);
  langConfigService.registerConfiguration(
      'linkedEditingTestLangage',
      LanguageConfiguration(wordPattern: RegExp(r'[a-zA-Z]+')));

  final TextModel model = TextModel(
    text,
    'linkedEditingTestLangage',
    TextModel.DEFAULT_CREATION_OPTIONS,
    associatedResource: URI.parse('test:somefile.ttt'),
    undoRedoService: UndoRedoService(_DialogService(), _NotificationService()),
    languageService: _LanguageService(),
    languageConfigurationService: langConfigService,
    instantiationService: _InstantiationService(),
  );
  final _FakeEditor editor = _FakeEditor(model);
  final LanguageFeaturesService languageFeaturesService =
      LanguageFeaturesService();
  final LanguageFeatureDebounceService debounceService =
      LanguageFeatureDebounceService(_LogService(), _EnvironmentService());
  final _ContextKeyService contextKeyService = _ContextKeyService();
  final _TestProvider provider = _TestProvider(wordPattern);

  languageFeaturesService.linkedEditingRangeProvider
      .register(<String, Object?>{'scheme': 'test'}, provider);
  editor.updateOptions(<String, Object?>{'linkedEditing': true});

  final LinkedEditingContribution contribution = LinkedEditingContribution(
    editor,
    contextKeyService,
    languageFeaturesService,
    langConfigService,
    debounceService,
  );
  contribution.setDebounceDuration(0);
  editor.getContributionImpl = (String id) =>
      id == LinkedEditingContribution.ID ? contribution : null;

  _expectState(states.first, editor, contribution, 'initial state');

  for (int i = 0; i < ops.length; i++) {
    final Map<String, Object?> op = (ops[i] as Map).cast<String, Object?>();
    _expectState(states[i], editor, contribution, 'state before op#$i ${op['op']}');
    await _applyOp(editor, contribution, op);
  }

  // final 30ms settle of the official fixture
  await contribution.currentUpdateTriggerPromise;
  await contribution.currentSyncTriggerPromise;
  await contribution.currentUpdateTriggerPromise;
  await contribution.currentSyncTriggerPromise;
  await _flushMicrotasks();

  final Map<String, Object?> finalState =
      (finalRecord['state'] as Map).cast<String, Object?>();
  _expectState(finalState, editor, contribution, 'final state');

  // official assertion: model.getValue() === expectedEndText
  final String actual = model.getValue();
  _expectEqual(actual, finalRecord['actual'], 'final actual (model text)');
  _expectEqual(actual, finalRecord['expected'], 'official expected text');

  contribution.dispose();
  editor.dispose();
  model.dispose();
}

Future<void> _applyOp(
  _FakeEditor editor,
  LinkedEditingContribution contribution,
  Map<String, Object?> op,
) async {
  final bool awaited = op['awaited'] == true;
  final String kind = op['op'] as String;
  switch (kind) {
    case 'setPosition':
      editor.setPosition(
          Position(_intOf(op['lineNumber']), _intOf(op['column'])),
          'api');
      if (awaited) {
        await contribution.currentUpdateTriggerPromise;
        await _flushMicrotasks();
      }
      break;
    case 'setSelection':
      final List<Object?> r = (op['range'] as List).cast<Object?>();
      editor.setSelection(
          Range(_intOf(r[0]), _intOf(r[1]), _intOf(r[2]), _intOf(r[3])),
          'api');
      if (awaited) {
        await contribution.currentUpdateTriggerPromise;
        await _flushMicrotasks();
      }
      break;
    case 'executeEdits':
      final List<Object?> edits = (op['edits'] as List).cast<Object?>();
      editor.executeEdits(
        'test',
        edits
            .map<Object?>((Object? raw) {
              final Map<String, Object?> e =
                  (raw as Map).cast<String, Object?>();
              final List<Object?> rr = (e['range'] as List).cast<Object?>();
              return ISingleEditOperation(
                  Range(_intOf(rr[0]), _intOf(rr[1]), _intOf(rr[2]),
                      _intOf(rr[3])),
                  (e['text'] as String?));
            })
            .toList(),
      );
      if (awaited) {
        await contribution.currentUpdateTriggerPromise;
        await _flushMicrotasks();
      }
      break;
    case 'updateRanges':
      await contribution.updateRanges();
      await contribution.currentSyncTriggerPromise;
      await _flushMicrotasks();
      break;
    case 'runCommand':
      final String id = op['commandId'] as String;
      if (id == 'undo') {
        await editor.undo();
      } else if (id == 'redo') {
        await editor.redo();
      }
      if (awaited) {
        await _flushMicrotasks();
      }
      break;
    case 'trigger':
      final String handlerId = op['handlerId'] as String;
      final Object? source = op['source'];
      final Map<String, Object?> payload =
          (op['payload'] as Map).cast<String, Object?>();
      switch (handlerId) {
        case 'type':
          editor.type(source as String?, payload['text'] as String? ?? '');
          break;
        case 'paste':
          editor.paste(source as String?, payload['text'] as String? ?? '');
          break;
        case 'deleteLeft':
          editor.deleteLeft();
          break;
        case 'deleteWordLeft':
          editor.deleteWordLeft();
          break;
        case 'deleteAllLeft':
          editor.deleteAllLeft();
          break;
        default:
          fail('unknown handler $handlerId');
      }
      if (awaited) {
        await contribution.currentSyncTriggerPromise;
        await _flushMicrotasks();
      }
      break;
    default:
      fail('unknown op $kind');
  }
}

Future<void> _flushMicrotasks() async {
  await Future<void>.value();
  await Future<void>.value();
  await Future<void>.value();
}

void _expectState(
  Object? rawState,
  _FakeEditor editor,
  LinkedEditingContribution contribution,
  String step,
) {
  if (rawState == null) {
    return;
  }
  final Map<String, Object?> expected =
      (rawState as Map).cast<String, Object?>();
  final TextModel model = editor.model;
  final Map<String, Object?> actual = <String, Object?>{
    'text': model.getValue(),
    'versionId': model.getVersionId(),
    'selections': editor.getSelections().map<Object?>((Selection s) => <Object?>[
          s.selectionStartLineNumber,
          s.selectionStartColumn,
          s.positionLineNumber,
          s.positionColumn,
        ]).toList(),
    'decorations': editor.currentDecorationsForTest
        .map<Object?>((Range r) => <Object?>[
              r.startLineNumber,
              r.startColumn,
              r.endLineNumber,
              r.endColumn,
            ])
        .toList(),
  };
  _expectEqual(actual['text'], expected['text'], '$step: text');
  _expectEqual(actual['versionId'], expected['versionId'], '$step: versionId');
  _expectEqual(
      actual['selections'], expected['selections'], '$step: selections');
  _expectEqual(
      actual['decorations'], expected['decorations'], '$step: decorations');
}

void _expectEqual(Object? actual, Object? expected, String step) {
  final String a = jsonEncode(actual);
  final String e = jsonEncode(expected);
  if (a != e) {
    fail('mismatch at $step:\n  expected: $e\n  actual:   $a');
  }
}

int _intOf(Object? v) => (v as num).toInt();

// ===========================================================================
// Official fixture pieces.
// ===========================================================================

class _TestProvider implements LinkedEditingRangeProvider {
  _TestProvider(this.wordPattern);

  final RegExp? wordPattern;

  @override
  Object? provideLinkedEditingRanges(
      Object model, Object position, Object token) {
    final TextModel textModel = model as TextModel;
    final dynamic wordAtPos = textModel.getWordAtPosition(position as Position);
    if (wordAtPos != null) {
      final List<FindMatch> matches = textModel.findMatches(
          wordAtPos.word as String,
          false,
          false,
          true,
          USUAL_WORD_SEPARATORS,
          false);
      return LinkedEditingRanges(
          ranges: matches.map<IRange>((FindMatch m) => m.range).toList(),
          wordPattern: wordPattern);
    }
    return LinkedEditingRanges(
        ranges: <IRange>[], wordPattern: wordPattern);
  }
}

class _TestLanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {
  _TestLanguageConfigurationService(this._registry);

  final LanguageConfigurationRegistry _registry;

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _noopEventOf<LanguageConfigurationServiceChangeEvent>();

  @override
  IDisposable registerConfiguration(
          String languageId, LanguageConfiguration configuration,
          [int? priority]) =>
      _registry.registerConfiguration(languageId, configuration, priority ?? 0);

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _registry.getLanguageConfiguration(languageId) ??
      ResolvedLanguageConfiguration('unknown', LanguageConfiguration());
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'linkedEditingTestLangage';
}

class _LanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _InstantiationService implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DialogService {
  Future<Map<String, Object?>> confirm(Object? options) async =>
      <String, Object?>{'confirmed': true};
  Future<Object?> show(Object? options) async => null;
}

class _NotificationService {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
  void notify(Object? m) {}
}

class _LogService implements IDebounceLogService {
  @override
  void trace(String message) {}
  @override
  void debug(String message) {}
}

class _EnvironmentService implements IDebounceEnvironmentService {
  @override
  bool get isExtensionDevelopment => false;
  @override
  bool get isBuilt => true;
}

class _ContextKeyService implements IContextKeyServiceType {
  final Map<String, Object?> values = <String, Object?>{};

  @override
  IContextKey<T> createKey<T>(String key, T? defaultValue) =>
      _SimpleContextKey<T>(this, key, defaultValue);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _SimpleContextKey<T> implements IContextKey<T> {
  _SimpleContextKey(this._service, this._key, this._defaultValue);

  final _ContextKeyService _service;
  final String _key;
  final T? _defaultValue;

  @override
  void set(T value) {
    _service.values[_key] = value;
  }

  @override
  void reset() {
    _service.values.remove(_key);
  }

  @override
  T? get_() => (_service.values.containsKey(_key)
      ? _service.values[_key] as T?
      : _defaultValue);
}

// ===========================================================================
// Fake editor: the surface used by LinkedEditingContribution + the official
// test's command semantics, on top of the REAL TextModel undo-redo stack.
// ===========================================================================

class _ViewModelShim {
  _ViewModelShim(this._editor);

  final _FakeEditor _editor;

  int getPrevEditOperationType() => _editor._prevEditOperationType;
  void setPrevEditOperationType(int value) {
    _editor._prevEditOperationType = value;
  }
}

class _FakeDecorations {
  _FakeDecorations(this._editor);

  final _FakeEditor _editor;
  final List<String> _ids = <String>[];

  int get length => _ids.length;

  Range? getRange(int index) {
    if (index < 0 || index >= _ids.length) {
      return null;
    }
    return _editor.model.getDecorationRange(_ids[index]);
  }

  List<Range> getRanges() {
    final List<Range> result = <Range>[];
    for (int i = 0; i < _ids.length; i++) {
      final Range? r = _editor.model.getDecorationRange(_ids[i]);
      if (r != null) {
        result.add(r);
      }
    }
    return result;
  }

  void set(List<Object?> decorations) {
    final List<IModelDeltaDecoration> deltas =
        decorations.map<IModelDeltaDecoration>((Object? raw) {
      final Map<String, Object?> d = (raw as Map).cast<String, Object?>();
      return IModelDeltaDecoration(
        d['range'] as IRange,
        d['options'] as Object,
      );
    }).toList();
    final List<String> newIds =
        _editor.model.deltaDecorations(_ids.toList(), deltas);
    _ids
      ..clear()
      ..addAll(newIds);
  }

  void clear() {
    if (_ids.isEmpty) {
      return;
    }
    _editor.model.deltaDecorations(_ids.toList(), <IModelDeltaDecoration>[]);
    _ids.clear();
  }
}

class _FakeEditor {
  _FakeEditor(this.model) {
    _selection = Selection(1, 1, 1, 1);
    _prevEditOperationType = EditOperationType.Other;
    _decorations = _FakeDecorations(this);
    _viewModel = _ViewModelShim(this);
    _ensureMarker();
    _contentSub = model.onDidChangeContent((Map<String, dynamic> e) {
      _onDidChangeModelContent.fire(e);
    });
    _languageConfigSub =
        model.onDidChangeLanguageConfiguration((Map<String, dynamic> e) {
      _onDidChangeModelLanguageConfiguration.fire(e);
    });
  }

  final TextModel model;
  late Selection _selection;
  int _prevEditOperationType = EditOperationType.Other;
  late final _FakeDecorations _decorations;
  late final _ViewModelShim _viewModel;
  late IDisposable _contentSub;
  late IDisposable _languageConfigSub;
  LinkedEditingContribution? Function(String id)? getContributionImpl;
  String? _selectionMarkerId;

  bool linkedEditing = false;
  bool renameOnType = false;

  final Emitter<Map<String, dynamic>> _onDidChangeModelContent =
      Emitter<Map<String, dynamic>>();
  final Emitter<Map<String, dynamic>> _onDidChangeModelLanguageConfiguration =
      Emitter<Map<String, dynamic>>();
  final Emitter<Object?> _onDidChangeCursorPosition = Emitter<Object?>();
  final Emitter<Object?> _onDidChangeCursorSelection = Emitter<Object?>();
  final Emitter<Object?> _onDidChangeModel = Emitter<Object?>();
  final Emitter<Object?> _onDidChangeModelLanguage = Emitter<Object?>();
  final Emitter<Object?> _onDidChangeConfiguration = Emitter<Object?>();
  final Emitter<Object?> _onDidChangeModelDecorations = Emitter<Object?>();

  Event<Map<String, dynamic>> get onDidChangeModelContent =>
      _onDidChangeModelContent.event;
  Event<Map<String, dynamic>> get onDidChangeModelLanguageConfiguration =>
      _onDidChangeModelLanguageConfiguration.event;
  Event<Object?> get onDidChangeCursorPosition =>
      _onDidChangeCursorPosition.event;
  Event<Object?> get onDidChangeCursorSelection =>
      _onDidChangeCursorSelection.event;
  Event<Object?> get onDidChangeModel => _onDidChangeModel.event;
  Event<Object?> get onDidChangeModelLanguage => _onDidChangeModelLanguage.event;
  Event<Object?> get onDidChangeConfiguration => _onDidChangeConfiguration.event;
  Event<Object?> get onDidChangeModelDecorations =>
      _onDidChangeModelDecorations.event;

  Object? getContribution(String id) => getContributionImpl?.call(id);

  Object? createDecorationsCollection() => _decorations;

  List<Range> get currentDecorationsForTest => _decorations.getRanges();

  void updateOptions(Map<String, Object?> options) {
    if (options.containsKey('linkedEditing')) {
      linkedEditing = options['linkedEditing'] == true;
    }
    if (options.containsKey('renameOnType')) {
      renameOnType = options['renameOnType'] == true;
    }
  }

  Object? getOption(int id) {
    if (id == EditorOption.linkedEditing) {
      return linkedEditing;
    }
    if (id == EditorOption.renameOnType) {
      return renameOnType;
    }
    return null;
  }

  bool hasModel() => true;
  TextModel getModel() => model;

  Position getPosition() => _selection.getPosition();

  List<Selection> getSelections() => <Selection>[_selection];

  // ignore: unused_element — invoked dynamically by LinkedEditingContribution.
  dynamic _getViewModel() => _viewModel;

  dynamic getViewModel() => _viewModel;

  void setPosition(Position position, [String? source]) {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    _selection =
        Selection(position.lineNumber, position.column, position.lineNumber,
            position.column);
    _ensureMarker();
    _fireCursor(source ?? 'api', old, oldVersion);
  }

  void setSelection(IRange selection, [String? source]) {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    _selection = Selection(selection.startLineNumber, selection.startColumn,
        selection.endLineNumber, selection.endColumn);
    _ensureMarker();
    _fireCursor(source ?? 'api', old, oldVersion);
  }

  void _fireCursor(String source, Position oldPosition, int oldVersion) {
    final Map<String, Object?> e = <String, Object?>{
      'position': _selection.getPosition(),
      'secondaryPositions': <Object?>[],
      'modelVersionId': model.getVersionId(),
      'oldPosition': oldPosition,
      'oldModelVersionId': oldVersion,
      'source': source,
      'reason': 0,
    };
    _onDidChangeCursorSelection.fire(e);
    _onDidChangeCursorPosition.fire(e);
  }

  // Cursor selection is tracked by a model decoration (same stickiness as
  // the real Cursor: AlwaysGrowsWhenTypingAtEdges), so undo/redo and mirror
  // edits recover the selection exactly like `readSelectionFromMarkers`.
  void _ensureMarker() {
    final List<String> ids = model.deltaDecorations(
      _selectionMarkerId == null
          ? <String>[]
          : <String>[_selectionMarkerId!],
      <IModelDeltaDecoration>[
        IModelDeltaDecoration(
          _selection,
          IModelDecorationOptions(
            description: 'cursor',
            stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
          ),
        ),
      ],
    );
    _selectionMarkerId = ids.isEmpty ? null : ids.first;
  }

  Selection _readMarker() {
    final Range? r = _selectionMarkerId == null
        ? null
        : model.getDecorationRange(_selectionMarkerId!);
    if (r == null) {
      return _selection;
    }
    if (_selection.isEmpty() && !r.isEmpty()) {
      return Selection(
          r.endLineNumber, r.endColumn, r.endLineNumber, r.endColumn);
    }
    return Selection(
        r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn);
  }

  // ---- text editing -------------------------------------------------------

  List<Selection>? pushReplace(IRange range, String text,
      {required TextModelEditSource reason}) {
    final int targetLine = range.startLineNumber;
    final int targetColumn = range.startColumn + text.length;
    final List<Selection>? result = model.pushEditOperations(
      <Selection>[_selection],
      <Object?>[ISingleEditOperation(range, text)],
      (dynamic dynamicinverseEditOperations) => <Selection>[
        Selection(targetLine, targetColumn, targetLine, targetColumn),
      ],
      null,
      reason,
    );
    return result;
  }

  void _commitSelection(List<Selection>? result) {
    if (result != null && result.isNotEmpty) {
      _selection = result.first;
    }
  }

  void executeEdits(String source, List<Object?> edits,
      [List<Selection>? endCursorState]) {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    final TextModelEditSource reason = source == 'linkedEditing'
        ? EditSources.unknown(name: 'linkedEditing')
        : EditSources.unknown(name: source);
    // The ported contribution hands over `{range, text}` maps (as in TS);
    // the ported TextModel validates typed edit operations, so normalize here.
    final List<Object?> normalized =
        edits.map<Object?>((Object? raw) {
      if (raw is Map) {
        final Map<String, Object?> e = raw.cast<String, Object?>();
        return ISingleEditOperation(
            e['range'] as IRange, e['text'] as String?);
      }
      return raw;
    }).toList();
    _ensureMarker();
    model.pushEditOperations(
      <Selection>[_selection],
      normalized,
      (dynamic dynamicinverseEditOperations) => endCursorState,
      null,
      reason,
    );
    if (endCursorState != null && endCursorState.isNotEmpty) {
      _selection = endCursorState.first;
    } else {
      _selection = _readMarker();
    }
    _ensureMarker();
    _fireCursor(source, old, oldVersion);
  }

  void type(String? source, String text) {
    if (text.isEmpty) {
      return;
    }
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    for (final int codePoint in text.runes) {
      final String ch = String.fromCharCode(codePoint);
      final int opType = getTypingOperation(ch, _prevEditOperationType);
      if (shouldPushStackElementBetween(_prevEditOperationType, opType)) {
        model.pushStackElement();
      }
      final IRange range = Range(
          _selection.selectionStartLineNumber,
          _selection.selectionStartColumn,
          _selection.positionLineNumber,
          _selection.positionColumn);
      _ensureMarker();
      final List<Selection>? result = pushReplace(range, ch,
          reason: EditSources.cursor(
              kind: 'type', detailedSource: source));
      _commitSelection(result);
      _ensureMarker();
      _prevEditOperationType = opType;
    }
    _fireCursor(source ?? 'keyboard', old, oldVersion);
  }

  void paste(String? source, String text) {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    model.pushStackElement();
    final IRange range = Range(
        _selection.selectionStartLineNumber,
        _selection.selectionStartColumn,
        _selection.positionLineNumber,
        _selection.positionColumn);
    _ensureMarker();
    final List<Selection>? result = pushReplace(range, text,
        reason: EditSources.cursor(
            kind: 'executeCommands', detailedSource: 'paste'));
    _commitSelection(result);
    _ensureMarker();
    _prevEditOperationType = EditOperationType.Other;
    model.pushStackElement();
    _fireCursor(source ?? 'keyboard', old, oldVersion);
  }

  void deleteLeft() {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    if (_prevEditOperationType != EditOperationType.DeletingLeft) {
      model.pushStackElement();
    }
    final IRange range = _selection.isEmpty()
        ? _deleteLeftRange()
        : Range(_selection.selectionStartLineNumber,
            _selection.selectionStartColumn, _selection.positionLineNumber,
            _selection.positionColumn);
    _ensureMarker();
    if (!Range.isEmptyStatic(range)) {
      final List<Selection>? result = pushReplace(range, '',
          reason: EditSources.cursor(
              kind: 'executeCommands', detailedSource: 'deleteLeft'));
      _commitSelection(result);
    }
    _ensureMarker();
    _prevEditOperationType = EditOperationType.DeletingLeft;
    _fireCursor('keyboard', old, oldVersion);
  }

  IRange _deleteLeftRange() {
    final Position pos = _selection.getPosition();
    if (pos.column > 1) {
      final String line = model.getLineContent(pos.lineNumber);
      int startColumn = pos.column - 1;
      final int high = line.codeUnitAt(startColumn - 1);
      if (high >= 0xDC00 &&
          high <= 0xDFFF &&
          startColumn - 1 > 0 &&
          line.codeUnitAt(startColumn - 2) >= 0xD800 &&
          line.codeUnitAt(startColumn - 2) <= 0xDBFF) {
        startColumn -= 1;
      }
      return Range(pos.lineNumber, startColumn, pos.lineNumber, pos.column);
    }
    if (pos.lineNumber > 1) {
      final int prevLine = pos.lineNumber - 1;
      final int maxColumn = model.getLineMaxColumn(prevLine);
      return Range(prevLine, maxColumn - 1, prevLine, maxColumn);
    }
    return Range(pos.lineNumber, pos.column, pos.lineNumber, pos.column);
  }

  void deleteWordLeft() {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    model.pushStackElement();
    final IRange range = _selection.isEmpty()
        ? _deleteWordLeftRange()
        : Range(_selection.selectionStartLineNumber,
            _selection.selectionStartColumn, _selection.positionLineNumber,
            _selection.positionColumn);
    _ensureMarker();
    if (!Range.isEmptyStatic(range)) {
      final List<Selection>? result = pushReplace(range, '',
          reason: EditSources.cursor(
              kind: 'executeCommands', detailedSource: 'deleteWordLeft'));
      _commitSelection(result);
    }
    _ensureMarker();
    _prevEditOperationType = EditOperationType.Other;
    model.pushStackElement();
    _fireCursor('keyboard', old, oldVersion);
  }

  IRange _deleteWordLeftRange() {
    final Position pos = _selection.getPosition();
    if (pos.column == 1) {
      return Range(pos.lineNumber, pos.column, pos.lineNumber, pos.column);
    }
    final String line = model.getLineContent(pos.lineNumber);
    int column = pos.column;
    while (column > 1) {
      final int code = line.codeUnitAt(column - 2);
      if (code == 0x20 || code == 0x09) {
        column--;
      } else {
        break;
      }
    }
    final dynamic word = model.getWordAtPosition(Position(pos.lineNumber, column - 1));
    int startColumn = column;
    if (word != null && (word.endColumn as int) >= column) {
      startColumn = word.startColumn as int;
    }
    return Range(pos.lineNumber, startColumn, pos.lineNumber, pos.column);
  }

  void deleteAllLeft() {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    model.pushStackElement();
    final int line = _selection.selectionStartLineNumber;
    final IRange range = Range(line, 1, _selection.positionLineNumber,
        _selection.positionColumn);
    _ensureMarker();
    if (!Range.isEmptyStatic(range)) {
      final List<Selection>? result = pushReplace(range, '',
          reason: EditSources.unknown(name: 'deleteAllLeft'));
      _commitSelection(result);
    }
    _ensureMarker();
    _prevEditOperationType = EditOperationType.Other;
    model.pushStackElement();
    _fireCursor('keyboard', old, oldVersion);
  }

  void popUndoStop() {
    model.popStackElement();
  }

  void pushUndoStop() {
    model.pushStackElement();
  }

  Future<void> undo() async {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    final Object? r = model.undo();
    if (r is Future) {
      await r;
    }
    _selection = _readMarker();
    _ensureMarker();
    _prevEditOperationType = EditOperationType.Other;
    _fireCursor('undo', old, oldVersion);
  }

  Future<void> redo() async {
    final Position old = _selection.getPosition();
    final int oldVersion = model.getVersionId();
    final Object? r = model.redo();
    if (r is Future) {
      await r;
    }
    _selection = _readMarker();
    _ensureMarker();
    _prevEditOperationType = EditOperationType.Other;
    _fireCursor('redo', old, oldVersion);
  }

  void trigger(String? source, String handlerId, Map<String, Object?> payload) {
    if (handlerId == 'type') {
      type(source, (payload['text'] as String?) ?? '');
    } else if (handlerId == 'paste') {
      paste(source, (payload['text'] as String?) ?? '');
    } else {
      fail('unknown trigger handler $handlerId');
    }
  }

  void dispose() {
    _contentSub.dispose();
    _languageConfigSub.dispose();
    _onDidChangeModelContent.dispose();
    _onDidChangeModelLanguageConfiguration.dispose();
    _onDidChangeCursorPosition.dispose();
    _onDidChangeCursorSelection.dispose();
    _onDidChangeModel.dispose();
    _onDidChangeModelLanguage.dispose();
    _onDidChangeConfiguration.dispose();
    _onDidChangeModelDecorations.dispose();
  }
}

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

Event<T> _noopEventOf<T>() =>
    (dynamic listener, [dynamic thisArgs, dynamic disposables]) => const _Noop();
