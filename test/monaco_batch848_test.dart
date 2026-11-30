// Generated 1:1 from vscode/src/vs/editor/test/common/services/editorWebWorker.test.ts
// @bfbf12b (batch848, record-replay). Do not edit by hand — regenerate with
// tool/ts2dart/_gen_batch848.py.
//
// The official test bodies were executed (with real `await`s) against the REAL
// TypeScript `EditorWorker`, `MirrorModel`, `WorkerTextModelSyncServer`,
// `resolveLinesDiffComputerWithFallback`, `StringEdit` and a REAL `TextModel`.
// Every test-visible call is recorded as `{t:'sync'|'call'|'settle'|'reject',
// owner, method, args, result|error}` in real chronological order; this file
// replays them on the ported Dart implementation and compares the normalized
// results 1:1.
//
// Dart-side replay adaptations (all data-driven, no hand-written expectations):
//   * async methods: the `call` event starts the Dart `Future`; the later
//     `settle`/`reject` event awaits it. This reproduces the official
//     `SlowBackendWorker` ordering (computeDiff starts -> $acceptModelChanged ->
//     backend loaded -> diff settles). The "backend loaded" gate is a Completer
//     on `_SlowReplayWorker`, completed exactly when the recorded settle event
//     is reached; whether a worker is slow comes from the recorded
//     `workerKinds` (detected from the official subclass prototype chain).
//   * `sinon.stub(DefaultLinesDiffComputer.prototype, ...)`: Dart cannot patch
//     prototypes. The recorded stub configuration (method + returned
//     `LinesDiff`, including `hitTimeout`) is replayed through the port's
//     `defaultLinesDiffComputerFactory` seam with `_StubComputer`, a subclass
//     that recomputes the real diff and overrides only `hitTimeout`.
//   * `ILinesDiffWithFallback` fakes: the recorder captured each fake
//     computer's outcome (`fakeOutcome`: throws / returns a `LinesDiff`);
//     `_FakeComputer` rebuilds exactly that behaviour, and the real (ported)
//     `resolveLinesDiffComputerWithFallback` performs the verification and
//     fallback logic. `onUnexpectedError` messages are compared per step.
//   * `createTextModel` (official helper using sinon's TestInstantiationService)
//     is replaced by the same minimal fake-service shim used by batch844/846.
//   * `TextEdit` is read-only in Dart while the TS merge step mutates edits;
//     the port copies them into mutable carriers (see editorWebWorker.dart).
//     `_MutableTextEdit` here only feeds arguments back into the port.
//   * `test:file#<Date.now()>` model urls and `StopWatch` durations are
//     normalized by the recorder (stable urls / `'number'`), so the truth file
//     is byte-stable across runs.
//
// Skipped: none.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:async' show Completer, FutureOr;
import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show errorHandler, getErrorMessage, setUnexpectedErrorHandler;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/string_edit.dart'
    show ISerializedStringReplacement, StringEdit;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show IPosition, Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/common/core/word_helper.dart'
    show WordDefinition;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/default_lines_diff_computer/default_lines_diff_computer.dart'
    show DefaultLinesDiffComputer;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/document_diff_provider.dart'
    show IDocumentDiffProviderOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/lines_diff_computer.dart'
    show ILinesDiffComputer, ILinesDiffComputerOptions, LinesDiff;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/lines_diff_with_fallback.dart'
    show
        ILinesDiffWithFallback,
        LinesDiffWithFallbackComputer,
        resolveLinesDiffComputerWithFallback;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show TextEdit;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/mirror_text_model.dart'
    show IModelChangedEvent, IModelContentChange;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/services/editor_web_worker.dart'
    show EditorWorker, IDiffComputationResult, defaultLinesDiffComputerFactory;
import 'package:semi_design_flutter/src/monaco/editor/common/services/editor_worker.dart'
    show IStringDiffOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/services/text_model_sync/text_model_sync.impl.dart'
    show ICommonModel;
import 'package:semi_design_flutter/src/monaco/editor/common/services/text_model_sync/text_model_sync.protocol.dart'
    show RawModelData;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

// ===========================================================================
// Recorded truth (produced by tool/ts2dart/_batch848_truth.cjs).
// ===========================================================================
const String _truthJson = "{\"source\":\"editorWebWorker.test.ts\",\"cases\":[[\"EditorWebWorker > string diff metadata preserves timeout status (false)\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[{\"method\":\"computeDiff\",\"returns\":{\"changes\":[{\"original\":[1,2],\"modified\":[1,2],\"inner\":[{\"original\":[1,1,1,4],\"modified\":[1,1,1,4]}]}],\"moves\":[],\"hitTimeout\":false}}],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"worker:1\",\"method\":\"\$computeStringDiff\",\"args\":[\"aaa\\nzzz\",\"AAA\\nzzz\",{\"maxComputationTimeMs\":500,\"computeRawChanges\":false},\"advanced\"],\"interleaved\":false},{\"t\":\"settle\",\"id\":2,\"result\":{\"edit\":[{\"txt\":\"AAA\",\"pos\":0,\"len\":3}],\"isCoarse\":false}},{\"t\":\"sync\",\"owner\":\"StringEdit\",\"method\":\"fromJson\",\"args\":[[{\"txt\":\"AAA\",\"pos\":0,\"len\":3}]],\"result\":[\"stringEdit\",3]},{\"t\":\"sync\",\"owner\":\"stringEdit:3\",\"method\":\"apply\",\"args\":[\"aaa\\nzzz\"],\"result\":\"AAA\\nzzz\"}]}],[\"EditorWebWorker > string diff metadata preserves timeout status (true)\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[{\"method\":\"computeDiff\",\"returns\":{\"changes\":[{\"original\":[1,2],\"modified\":[1,2],\"inner\":[{\"original\":[1,1,1,4],\"modified\":[1,1,1,4]}]}],\"moves\":[],\"hitTimeout\":true}}],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"worker:1\",\"method\":\"\$computeStringDiff\",\"args\":[\"aaa\\nzzz\",\"AAA\\nzzz\",{\"maxComputationTimeMs\":500,\"computeRawChanges\":false},\"advanced\"],\"interleaved\":false},{\"t\":\"settle\",\"id\":2,\"result\":{\"edit\":[{\"txt\":\"AAA\",\"pos\":0,\"len\":3}],\"isCoarse\":true}},{\"t\":\"sync\",\"owner\":\"StringEdit\",\"method\":\"fromJson\",\"args\":[[{\"txt\":\"AAA\",\"pos\":0,\"len\":3}]],\"result\":[\"stringEdit\",3]},{\"t\":\"sync\",\"owner\":\"stringEdit:3\",\"method\":\"apply\",\"args\":[\"aaa\\nzzz\"],\"result\":\"AAA\\nzzz\"}]}],[\"EditorWebWorker > raw string diffs preserve unchanged inline text and timeout status (false)\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[{\"method\":\"computeDiffWithRawChanges\",\"returns\":{\"diff\":{\"changes\":[{\"original\":[1,2],\"modified\":[1,2],\"inner\":[{\"original\":[1,1,1,13],\"modified\":[1,1,1,13]}]}],\"moves\":[],\"hitTimeout\":false},\"rawChanges\":[{\"original\":[1,1,1,7],\"modified\":[1,1,1,7]},{\"original\":[1,8,1,13],\"modified\":[1,8,1,13]}]}}],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"worker:1\",\"method\":\"\$computeStringDiff\",\"args\":[\"beforezafter\",\"BEFOREzAFTER\",{\"maxComputationTimeMs\":500,\"computeRawChanges\":true},\"advanced\"],\"interleaved\":false},{\"t\":\"settle\",\"id\":2,\"result\":{\"edit\":[{\"txt\":\"BEFORE\",\"pos\":0,\"len\":6},{\"txt\":\"AFTER\",\"pos\":7,\"len\":5}],\"isCoarse\":false}},{\"t\":\"sync\",\"owner\":\"StringEdit\",\"method\":\"fromJson\",\"args\":[[{\"txt\":\"BEFORE\",\"pos\":0,\"len\":6},{\"txt\":\"AFTER\",\"pos\":7,\"len\":5}]],\"result\":[\"stringEdit\",3]},{\"t\":\"sync\",\"owner\":\"stringEdit:3\",\"method\":\"apply\",\"args\":[\"beforezafter\"],\"result\":\"BEFOREzAFTER\"}]}],[\"EditorWebWorker > raw string diffs preserve unchanged inline text and timeout status (true)\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[{\"method\":\"computeDiffWithRawChanges\",\"returns\":{\"diff\":{\"changes\":[{\"original\":[1,2],\"modified\":[1,2],\"inner\":[{\"original\":[1,1,1,13],\"modified\":[1,1,1,13]}]}],\"moves\":[],\"hitTimeout\":true},\"rawChanges\":[{\"original\":[1,1,1,7],\"modified\":[1,1,1,7]},{\"original\":[1,8,1,13],\"modified\":[1,8,1,13]}]}}],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"worker:1\",\"method\":\"\$computeStringDiff\",\"args\":[\"beforezafter\",\"BEFOREzAFTER\",{\"maxComputationTimeMs\":500,\"computeRawChanges\":true},\"advanced\"],\"interleaved\":false},{\"t\":\"settle\",\"id\":2,\"result\":{\"edit\":[{\"txt\":\"BEFORE\",\"pos\":0,\"len\":6},{\"txt\":\"AFTER\",\"pos\":7,\"len\":5}],\"isCoarse\":true}},{\"t\":\"sync\",\"owner\":\"StringEdit\",\"method\":\"fromJson\",\"args\":[[{\"txt\":\"BEFORE\",\"pos\":0,\"len\":6},{\"txt\":\"AFTER\",\"pos\":7,\"len\":5}]],\"result\":[\"stringEdit\",3]},{\"t\":\"sync\",\"owner\":\"stringEdit:3\",\"method\":\"apply\",\"args\":[\"beforezafter\"],\"result\":\"BEFOREzAFTER\"}]}],[\"EditorWebWorker > ICommonModel#offsetAt\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",1,1]],\"result\":0},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",1,2]],\"result\":1},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",1,17]],\"result\":16},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",2,1]],\"result\":17},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",2,4]],\"result\":20},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",3,1]],\"result\":45},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",5,30]],\"result\":95},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",5,31]],\"result\":95},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",5,1.7976931348623157e+308]],\"result\":95},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",6,30]],\"result\":95},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",1.7976931348623157e+308,30]],\"result\":95},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"offsetAt\",\"args\":[[\"P\",1.7976931348623157e+308,1.7976931348623157e+308]],\"result\":95}]}],[\"EditorWebWorker > ICommonModel#positionAt\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[0],\"result\":[\"P\",1,1]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[5e-324],\"result\":[\"P\",1,1]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[1],\"result\":[\"P\",1,2]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[16],\"result\":[\"P\",1,17]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[17],\"result\":[\"P\",2,1]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[20],\"result\":[\"P\",2,4]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[45],\"result\":[\"P\",3,1]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[95],\"result\":[\"P\",4,30]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[96],\"result\":[\"P\",4,30]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[99],\"result\":[\"P\",4,30]},{\"t\":\"sync\",\"owner\":\"model:1\",\"method\":\"positionAt\",\"args\":[\"MAX_VALUE\"],\"result\":[\"P\",4,30]}]}],[\"EditorWebWorker > ICommonModel#validatePosition, issue #15882\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"{\\\"id\\\": \\\"0001\\\",\\\"type\\\": \\\"donut\\\",\\\"name\\\": \\\"Cake\\\",\\\"image\\\":{\\\"url\\\": \\\"images/0001.jpg\\\",\\\"width\\\": 200,\\\"height\\\": 200},\\\"thumbnail\\\":{\\\"url\\\": \\\"images/thumbnails/0001.jpg\\\",\\\"width\\\": 32,\\\"height\\\": 32}}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"offsetAt\",\"args\":[[\"P\",1,2]],\"result\":1}]}],[\"EditorWebWorker > MoreMinimal\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-0\",[{\"range\":[\"R\",1,1,1,17],\"text\":\"This is line One\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":2,\"result\":[{\"range\":[\"R\",1,14,1,15],\"text\":\"O\"}]}]}],[\"EditorWebWorker > MoreMinimal, merge adjacent edits\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"one\",\"two\",\"three\",\"four\",\"five\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,2,1],\"text\":\"one\\ntwo\\nthree\\n\"},{\"range\":[\"R\",2,1,3,1],\"text\":\"\"},{\"range\":[\"R\",3,1,4,1],\"text\":\"\"},{\"range\":[\"R\",4,2,4,3],\"text\":\"4\"},{\"range\":[\"R\",5,3,5,5],\"text\":\"5\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[{\"range\":[\"R\",4,2,4,3],\"text\":\"4\"},{\"range\":[\"R\",5,3,5,5],\"text\":\"5\"}]}]}],[\"EditorWebWorker > MoreMinimal, issue #15385 newline changes only\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"{\",\"\\t\\\"a\\\":1\",\"}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,3,2],\"text\":\"{\\r\\n\\t\\\"a\\\":1\\r\\n}\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[]}]}],[\"EditorWebWorker > MoreMinimal, issue #15385 newline changes and other\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"{\",\"\\t\\\"a\\\":1\",\"}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,3,2],\"text\":\"{\\r\\n\\t\\\"b\\\":1\\r\\n}\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[{\"range\":[\"R\",2,3,2,4],\"text\":\"b\"}]}]}],[\"EditorWebWorker > MoreMinimal, issue #15385 newline changes and other 2/2\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"package main\",\"func foo() {\",\"}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",3,2,4,1000],\"text\":\"\\n\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[{\"range\":[\"R\",3,2,3,2],\"text\":\"\\n\"}]}]}],[\"EditorWebWorker > MoreMinimal preserves surrogate pairs\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"\\ud86d\\udead\\u9f455\\u9faf\\u874c\\u4db1a\\uff3ar\\ue25b\\u704b\\u32a3\\u73f8\\u7431\\u74b3AbD\\u9faa\\u9fab\\u85cf\\u34b1\\u34e5\\u34f93Ux\\u30c5\\u0401\\u0416a\\ue2f7\\u5053\\u5158\\u339c\\ud86d\\udff9\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,1,39],\"text\":\"\\u3222\\u9fc32\\u78f7\\ud873\\ude1a\\ufe62\\u3625\\u6010N\\ue4c5D\\u4dae\\u0451\\u3106\\u30db\\u9fc3\\u9fac\\u9fcda6\\u7eb7\\u51ac\\u7763\\u32a3\\u3231\\u353e\\u358f\\u357d\\u5167\\u519a7\\ue2f6\\u756b\\u7697\\u042d\\ud86d\\udd0d\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[{\"range\":[\"R\",1,1,1,8],\"text\":\"\\u3222\\u9fc32\\u78f7\\ud873\\ude1a\\ufe62\\u3625\\u6010N\\ue4c5D\\u4dae\\u0451\\u3106\\u30db\\u9fc3\\u9fac\\u9fcd\"},{\"range\":[\"R\",1,9,1,13],\"text\":\"6\\u7eb7\\u51ac\\u7763\"},{\"range\":[\"R\",1,14,1,39],\"text\":\"\\u3231\\u353e\\u358f\\u357d\\u5167\\u519a7\\ue2f6\\u756b\\u7697\\u042d\\ud86d\\udd0d\"}]},{\"t\":\"sync\",\"owner\":\"helper\",\"method\":\"createTextModel\",\"args\":[\"\\ud86d\\udead\\u9f455\\u9faf\\u874c\\u4db1a\\uff3ar\\ue25b\\u704b\\u32a3\\u73f8\\u7431\\u74b3AbD\\u9faa\\u9fab\\u85cf\\u34b1\\u34e5\\u34f93Ux\\u30c5\\u0401\\u0416a\\ue2f7\\u5053\\u5158\\u339c\\ud86d\\udff9\"],\"result\":[\"textModel\",4],\"errors\":[]},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"applyEdits\",\"args\":[[{\"range\":[\"R\",1,1,1,8],\"text\":\"\\u3222\\u9fc32\\u78f7\\ud873\\ude1a\\ufe62\\u3625\\u6010N\\ue4c5D\\u4dae\\u0451\\u3106\\u30db\\u9fc3\\u9fac\\u9fcd\"},{\"range\":[\"R\",1,9,1,13],\"text\":\"6\\u7eb7\\u51ac\\u7763\"},{\"range\":[\"R\",1,14,1,39],\"text\":\"\\u3231\\u353e\\u358f\\u357d\\u5167\\u519a7\\ue2f6\\u756b\\u7697\\u042d\\ud86d\\udd0d\"}]],\"result\":null},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"getValue\",\"args\":[],\"result\":\"\\u3222\\u9fc32\\u78f7\\ud873\\ude1a\\ufe62\\u3625\\u6010N\\ue4c5D\\u4dae\\u0451\\u3106\\u30db\\u9fc3\\u9fac\\u9fcda6\\u7eb7\\u51ac\\u7763\\u32a3\\u3231\\u353e\\u358f\\u357d\\u5167\\u519a7\\ue2f6\\u756b\\u7697\\u042d\\ud86d\\udd0d\"}]}],[\"EditorWebWorker > MoreMinimal falls back when a range follows an unpaired high surrogate\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"aX\\ud83dy\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,1,5],\"text\":\"bX\\ud83d\\ude00y\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[{\"range\":[\"R\",1,1,1,5],\"text\":\"bX\\ud83d\\ude00y\"}]},{\"t\":\"sync\",\"owner\":\"helper\",\"method\":\"createTextModel\",\"args\":[\"aX\\ud83dy\"],\"result\":[\"textModel\",4],\"errors\":[]},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"applyEdits\",\"args\":[[{\"range\":[\"R\",1,1,1,5],\"text\":\"bX\\ud83d\\ude00y\"}]],\"result\":null},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"getValue\",\"args\":[],\"result\":\"bX\\ud83d\\ude00y\"}]}],[\"EditorWebWorker > MoreMinimal can delete an unpaired high surrogate at the end of a line\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"AB\\ud83d\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,1,4],\"text\":\"AB\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[{\"range\":[\"R\",1,3,1,4],\"text\":\"\"}]},{\"t\":\"sync\",\"owner\":\"helper\",\"method\":\"createTextModel\",\"args\":[\"AB\\ud83d\"],\"result\":[\"textModel\",4],\"errors\":[]},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"applyEdits\",\"args\":[[{\"range\":[\"R\",1,3,1,4],\"text\":\"\"}]],\"result\":null},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"getValue\",\"args\":[],\"result\":\"AB\"}]}],[\"EditorWebWorker > MoreMinimal falls back when inserting after an unpaired high surrogate at the end of a line\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"AB\\ud83d\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$computeMoreMinimalEdits\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,1,4],\"text\":\"AB\\ud83dX\"}],false],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":[{\"range\":[\"R\",1,1,1,4],\"text\":\"AB\\ud83dX\"}]},{\"t\":\"sync\",\"owner\":\"helper\",\"method\":\"createTextModel\",\"args\":[\"AB\\ud83d\"],\"result\":[\"textModel\",4],\"errors\":[]},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"applyEdits\",\"args\":[[{\"range\":[\"R\",1,1,1,4],\"text\":\"AB\\ud83dX\"}]],\"result\":null},{\"t\":\"sync\",\"owner\":\"textModel:4\",\"method\":\"getValue\",\"args\":[],\"result\":\"AB\\ud83dX\"}]}],[\"EditorWebWorker > computeHumanReadableDiff 1\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"function test() {}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$computeHumanReadableDiff\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,1,1],\"text\":\"\\n/** Some Comment */\\n\"}],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false}],\"result\":{\"edits\":[{\"range\":[\"R\",1,1,1,1],\"text\":\"\\n/** Some Comment */\\n\"}],\"mapped\":[{\"range\":\"[1,1 -> 1,1]\",\"text\":\"\\n/** Some Comment */\\n\"}]}},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"function test() {}\"},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"function test() {}\"}]}],[\"EditorWebWorker > computeHumanReadableDiff 2\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"function test() {}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$computeHumanReadableDiff\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,1,9007199254740991],\"text\":\"function test(myParam: number) { console.log(myParam); }\"}],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false}],\"result\":{\"edits\":[{\"range\":[\"R\",1,15,1,15],\"text\":\"myParam: number\"},{\"range\":[\"R\",1,18,1,18],\"text\":\" console.log(myParam); \"}],\"mapped\":[{\"range\":\"[1,15 -> 1,15]\",\"text\":\"myParam: number\"},{\"range\":\"[1,18 -> 1,18]\",\"text\":\" console.log(myParam); \"}]}},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"function test() {}\"},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"function test() {}\"}]}],[\"EditorWebWorker > computeHumanReadableDiff 3\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"\",\"\",\"\",\"\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$computeHumanReadableDiff\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",2,1,3,20],\"text\":\"function test(myParam: number) { console.log(myParam); }\\n\\n\"}],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false}],\"result\":{\"edits\":[{\"range\":[\"R\",2,1,2,1],\"text\":\"function test(myParam: number) { console.log(myParam); }\\n\"}],\"mapped\":[{\"range\":\"[2,1 -> 2,1]\",\"text\":\"function test(myParam: number) { console.log(myParam); }\\n\"}]}},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"\\n\\n\\n\"},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"\\n\\n\\n\"}]}],[\"EditorWebWorker > computeHumanReadableDiff 4\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"function algorithm() {}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$computeHumanReadableDiff\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,1,9007199254740991],\"text\":\"function alm() {}\"}],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false}],\"result\":{\"edits\":[{\"range\":[\"R\",1,10,1,19],\"text\":\"alm\"}],\"mapped\":[{\"range\":\"[1,10 -> 1,19]\",\"text\":\"alm\"}]}},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"function algorithm() {}\"},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"function algorithm() {}\"}]}],[\"EditorWebWorker > [Bug] Getting Message \\\"Overlapping ranges are not allowed\\\" and nothing happens with Inline-Chat \",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"const API = require('../src/api');\",\"\",\"describe('API', () => {\",\"  let api;\",\"  let database;\",\"\",\"  beforeAll(() => {\",\"    database = {\",\"      getAllBooks: jest.fn(),\",\"      getBooksByAuthor: jest.fn(),\",\"      getBooksByTitle: jest.fn(),\",\"    };\",\"    api = new API(database);\",\"  });\",\"\",\"  describe('GET /books', () => {\",\"    it('should return all books', async () => {\",\"      const mockBooks = [{ title: 'Book 1' }, { title: 'Book 2' }];\",\"      database.getAllBooks.mockResolvedValue(mockBooks);\",\"\",\"      const req = {};\",\"      const res = {\",\"        json: jest.fn(),\",\"      };\",\"\",\"      await api.register({\",\"        get: (path, handler) => {\",\"          if (path === '/books') {\",\"            handler(req, res);\",\"          }\",\"        },\",\"      });\",\"\",\"      expect(database.getAllBooks).toHaveBeenCalled();\",\"      expect(res.json).toHaveBeenCalledWith(mockBooks);\",\"    });\",\"  });\",\"\",\"  describe('GET /books/author/:author', () => {\",\"    it('should return books by author', async () => {\",\"      const mockAuthor = 'John Doe';\",\"      const mockBooks = [{ title: 'Book 1', author: mockAuthor }, { title: 'Book 2', author: mockAuthor }];\",\"      database.getBooksByAuthor.mockResolvedValue(mockBooks);\",\"\",\"      const req = {\",\"        params: {\",\"          author: mockAuthor,\",\"        },\",\"      };\",\"      const res = {\",\"        json: jest.fn(),\",\"      };\",\"\",\"      await api.register({\",\"        get: (path, handler) => {\",\"          if (path === `/books/author/\${mockAuthor}`) {\",\"            handler(req, res);\",\"          }\",\"        },\",\"      });\",\"\",\"      expect(database.getBooksByAuthor).toHaveBeenCalledWith(mockAuthor);\",\"      expect(res.json).toHaveBeenCalledWith(mockBooks);\",\"    });\",\"  });\",\"\",\"  describe('GET /books/title/:title', () => {\",\"    it('should return books by title', async () => {\",\"      const mockTitle = 'Book 1';\",\"      const mockBooks = [{ title: mockTitle, author: 'John Doe' }];\",\"      database.getBooksByTitle.mockResolvedValue(mockBooks);\",\"\",\"      const req = {\",\"        params: {\",\"          title: mockTitle,\",\"        },\",\"      };\",\"      const res = {\",\"        json: jest.fn(),\",\"      };\",\"\",\"      await api.register({\",\"        get: (path, handler) => {\",\"          if (path === `/books/title/\${mockTitle}`) {\",\"            handler(req, res);\",\"          }\",\"        },\",\"      });\",\"\",\"      expect(database.getBooksByTitle).toHaveBeenCalledWith(mockTitle);\",\"      expect(res.json).toHaveBeenCalledWith(mockBooks);\",\"    });\",\"  });\",\"});\",\"\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$computeHumanReadableDiff\",\"args\":[\"test:file#1-1\",[{\"range\":[\"R\",1,1,96,1],\"text\":\"const request = require('supertest');\\nconst API = require('../src/api');\\n\\ndescribe('API', () => {\\n  let api;\\n  let database;\\n\\n  beforeAll(() => {\\n    database = {\\n      getAllBooks: jest.fn(),\\n      getBooksByAuthor: jest.fn(),\\n      getBooksByTitle: jest.fn(),\\n    };\\n    api = new API(database);\\n  });\\n\\n  describe('GET /books', () => {\\n    it('should return all books', async () => {\\n      const mockBooks = [{ title: 'Book 1' }, { title: 'Book 2' }];\\n      database.getAllBooks.mockResolvedValue(mockBooks);\\n\\n      const response = await request(api.app).get('/books');\\n\\n      expect(database.getAllBooks).toHaveBeenCalled();\\n      expect(response.status).toBe(200);\\n      expect(response.body).toEqual(mockBooks);\\n    });\\n  });\\n\\n  describe('GET /books/author/:author', () => {\\n    it('should return books by author', async () => {\\n      const mockAuthor = 'John Doe';\\n      const mockBooks = [{ title: 'Book 1', author: mockAuthor }, { title: 'Book 2', author: mockAuthor }];\\n      database.getBooksByAuthor.mockResolvedValue(mockBooks);\\n\\n      const response = await request(api.app).get(`/books/author/\${mockAuthor}`);\\n\\n      expect(database.getBooksByAuthor).toHaveBeenCalledWith(mockAuthor);\\n      expect(response.status).toBe(200);\\n      expect(response.body).toEqual(mockBooks);\\n    });\\n  });\\n\\n  describe('GET /books/title/:title', () => {\\n    it('should return books by title', async () => {\\n      const mockTitle = 'Book 1';\\n      const mockBooks = [{ title: mockTitle, author: 'John Doe' }];\\n      database.getBooksByTitle.mockResolvedValue(mockBooks);\\n\\n      const response = await request(api.app).get(`/books/title/\${mockTitle}`);\\n\\n      expect(database.getBooksByTitle).toHaveBeenCalledWith(mockTitle);\\n      expect(response.status).toBe(200);\\n      expect(response.body).toEqual(mockBooks);\\n    });\\n  });\\n});\\n\"}],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false}],\"result\":{\"edits\":[{\"range\":[\"R\",1,1,1,1],\"text\":\"const request = require('supertest');\\n\"},{\"range\":[\"R\",21,1,22,1],\"text\":\"\"},{\"range\":[\"R\",22,13,26,6],\"text\":\"response =\"},{\"range\":[\"R\",26,13,26,13],\"text\":\"request(\"},{\"range\":[\"R\",26,17,33,1],\"text\":\"app).get('/books');\\n\"},{\"range\":[\"R\",35,14,35,44],\"text\":\"response.status).toBe(200);\\n      expect(response.body).toEqual\"},{\"range\":[\"R\",45,1,54,6],\"text\":\"      const response =\"},{\"range\":[\"R\",54,13,54,13],\"text\":\"request(\"},{\"range\":[\"R\",54,17,55,9],\"text\":\"app).\"},{\"range\":[\"R\",55,12,56,24],\"text\":\"(\"},{\"range\":[\"R\",56,54,60,9],\"text\":\"\"},{\"range\":[\"R\",63,14,63,44],\"text\":\"response.status).toBe(200);\\n      expect(response.body).toEqual\"},{\"range\":[\"R\",73,1,82,6],\"text\":\"      const response =\"},{\"range\":[\"R\",82,13,82,13],\"text\":\"request(\"},{\"range\":[\"R\",82,17,83,9],\"text\":\"app).\"},{\"range\":[\"R\",83,12,84,24],\"text\":\"(\"},{\"range\":[\"R\",84,52,88,9],\"text\":\"\"},{\"range\":[\"R\",91,14,91,44],\"text\":\"response.status).toBe(200);\\n      expect(response.body).toEqual\"}],\"mapped\":[{\"range\":\"[1,1 -> 1,1]\",\"text\":\"const request = require('supertest');\\n\"},{\"range\":\"[21,1 -> 22,1]\",\"text\":\"\"},{\"range\":\"[22,13 -> 26,6]\",\"text\":\"response =\"},{\"range\":\"[26,13 -> 26,13]\",\"text\":\"request(\"},{\"range\":\"[26,17 -> 33,1]\",\"text\":\"app).get('/books');\\n\"},{\"range\":\"[35,14 -> 35,44]\",\"text\":\"response.status).toBe(200);\\n      expect(response.body).toEqual\"},{\"range\":\"[45,1 -> 54,6]\",\"text\":\"      const response =\"},{\"range\":\"[54,13 -> 54,13]\",\"text\":\"request(\"},{\"range\":\"[54,17 -> 55,9]\",\"text\":\"app).\"},{\"range\":\"[55,12 -> 56,24]\",\"text\":\"(\"},{\"range\":\"[56,54 -> 60,9]\",\"text\":\"\"},{\"range\":\"[63,14 -> 63,44]\",\"text\":\"response.status).toBe(200);\\n      expect(response.body).toEqual\"},{\"range\":\"[73,1 -> 82,6]\",\"text\":\"      const response =\"},{\"range\":\"[82,13 -> 82,13]\",\"text\":\"request(\"},{\"range\":\"[82,17 -> 83,9]\",\"text\":\"app).\"},{\"range\":\"[83,12 -> 84,24]\",\"text\":\"(\"},{\"range\":\"[84,52 -> 88,9]\",\"text\":\"\"},{\"range\":\"[91,14 -> 91,44]\",\"text\":\"response.status).toBe(200);\\n      expect(response.body).toEqual\"}]}},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"const API = require('../src/api');\\n\\ndescribe('API', () => {\\n  let api;\\n  let database;\\n\\n  beforeAll(() => {\\n    database = {\\n      getAllBooks: jest.fn(),\\n      getBooksByAuthor: jest.fn(),\\n      getBooksByTitle: jest.fn(),\\n    };\\n    api = new API(database);\\n  });\\n\\n  describe('GET /books', () => {\\n    it('should return all books', async () => {\\n      const mockBooks = [{ title: 'Book 1' }, { title: 'Book 2' }];\\n      database.getAllBooks.mockResolvedValue(mockBooks);\\n\\n      const req = {};\\n      const res = {\\n        json: jest.fn(),\\n      };\\n\\n      await api.register({\\n        get: (path, handler) => {\\n          if (path === '/books') {\\n            handler(req, res);\\n          }\\n        },\\n      });\\n\\n      expect(database.getAllBooks).toHaveBeenCalled();\\n      expect(res.json).toHaveBeenCalledWith(mockBooks);\\n    });\\n  });\\n\\n  describe('GET /books/author/:author', () => {\\n    it('should return books by author', async () => {\\n      const mockAuthor = 'John Doe';\\n      const mockBooks = [{ title: 'Book 1', author: mockAuthor }, { title: 'Book 2', author: mockAuthor }];\\n      database.getBooksByAuthor.mockResolvedValue(mockBooks);\\n\\n      const req = {\\n        params: {\\n          author: mockAuthor,\\n        },\\n      };\\n      const res = {\\n        json: jest.fn(),\\n      };\\n\\n      await api.register({\\n        get: (path, handler) => {\\n          if (path === `/books/author/\${mockAuthor}`) {\\n            handler(req, res);\\n          }\\n        },\\n      });\\n\\n      expect(database.getBooksByAuthor).toHaveBeenCalledWith(mockAuthor);\\n      expect(res.json).toHaveBeenCalledWith(mockBooks);\\n    });\\n  });\\n\\n  describe('GET /books/title/:title', () => {\\n    it('should return books by title', async () => {\\n      const mockTitle = 'Book 1';\\n      const mockBooks = [{ title: mockTitle, author: 'John Doe' }];\\n      database.getBooksByTitle.mockResolvedValue(mockBooks);\\n\\n      const req = {\\n        params: {\\n          title: mockTitle,\\n        },\\n      };\\n      const res = {\\n        json: jest.fn(),\\n      };\\n\\n      await api.register({\\n        get: (path, handler) => {\\n          if (path === `/books/title/\${mockTitle}`) {\\n            handler(req, res);\\n          }\\n        },\\n      });\\n\\n      expect(database.getBooksByTitle).toHaveBeenCalledWith(mockTitle);\\n      expect(res.json).toHaveBeenCalledWith(mockBooks);\\n    });\\n  });\\n});\\n\"},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValue\",\"args\":[],\"result\":\"const API = require('../src/api');\\n\\ndescribe('API', () => {\\n  let api;\\n  let database;\\n\\n  beforeAll(() => {\\n    database = {\\n      getAllBooks: jest.fn(),\\n      getBooksByAuthor: jest.fn(),\\n      getBooksByTitle: jest.fn(),\\n    };\\n    api = new API(database);\\n  });\\n\\n  describe('GET /books', () => {\\n    it('should return all books', async () => {\\n      const mockBooks = [{ title: 'Book 1' }, { title: 'Book 2' }];\\n      database.getAllBooks.mockResolvedValue(mockBooks);\\n\\n      const req = {};\\n      const res = {\\n        json: jest.fn(),\\n      };\\n\\n      await api.register({\\n        get: (path, handler) => {\\n          if (path === '/books') {\\n            handler(req, res);\\n          }\\n        },\\n      });\\n\\n      expect(database.getAllBooks).toHaveBeenCalled();\\n      expect(res.json).toHaveBeenCalledWith(mockBooks);\\n    });\\n  });\\n\\n  describe('GET /books/author/:author', () => {\\n    it('should return books by author', async () => {\\n      const mockAuthor = 'John Doe';\\n      const mockBooks = [{ title: 'Book 1', author: mockAuthor }, { title: 'Book 2', author: mockAuthor }];\\n      database.getBooksByAuthor.mockResolvedValue(mockBooks);\\n\\n      const req = {\\n        params: {\\n          author: mockAuthor,\\n        },\\n      };\\n      const res = {\\n        json: jest.fn(),\\n      };\\n\\n      await api.register({\\n        get: (path, handler) => {\\n          if (path === `/books/author/\${mockAuthor}`) {\\n            handler(req, res);\\n          }\\n        },\\n      });\\n\\n      expect(database.getBooksByAuthor).toHaveBeenCalledWith(mockAuthor);\\n      expect(res.json).toHaveBeenCalledWith(mockBooks);\\n    });\\n  });\\n\\n  describe('GET /books/title/:title', () => {\\n    it('should return books by title', async () => {\\n      const mockTitle = 'Book 1';\\n      const mockBooks = [{ title: mockTitle, author: 'John Doe' }];\\n      database.getBooksByTitle.mockResolvedValue(mockBooks);\\n\\n      const req = {\\n        params: {\\n          title: mockTitle,\\n        },\\n      };\\n      const res = {\\n        json: jest.fn(),\\n      };\\n\\n      await api.register({\\n        get: (path, handler) => {\\n          if (path === `/books/title/\${mockTitle}`) {\\n            handler(req, res);\\n          }\\n        },\\n      });\\n\\n      expect(database.getBooksByTitle).toHaveBeenCalledWith(mockTitle);\\n      expect(res.json).toHaveBeenCalledWith(mockBooks);\\n    });\\n  });\\n});\\n\"}]}],[\"EditorWebWorker > ICommonModel#getValueInRange, issue #17424\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"package main\",\"func foo() {\",\"}\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"getValueInRange\",\"args\":[[\"R\",3,1,4,1]],\"result\":\"}\"}]}],[\"EditorWebWorker > textualSuggest, issue #17785\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"foobar\",\"f f\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"call\",\"id\":3,\"owner\":\"worker:1\",\"method\":\"\$textualSuggest\",\"args\":[[\"test:file#1-1\"],\"f\",\"[a-z]+\",\"img\"],\"interleaved\":false},{\"t\":\"settle\",\"id\":3,\"result\":{\"words\":[\"foobar\"],\"duration\":\"number\"}}]}],[\"EditorWebWorker > get words via iterator, issue #46930\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-1\",1,[\"one line\",\"two line\",\"\",\"past empty\",\"single\",\"\",\"and now we are done\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-1\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"model:2\",\"method\":\"words\",\"args\":[\"[a-z]+\",\"gim\"],\"result\":[\"one\",\"line\",\"two\",\"line\",\"past\",\"empty\",\"single\",\"and\",\"now\",\"we\",\"are\",\"done\"]}]}],[\"EditorWebWorker > diff fallback to the built-in algorithm > falls back when the package throws\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"fallback\",\"method\":\"resolve\",\"args\":[\"advanced-wasm\"],\"interleaved\":false,\"resolverOutcome\":{\"kind\":\"returns\",\"computer\":3}},{\"t\":\"settle\",\"id\":2,\"result\":[\"computer\",3]},{\"t\":\"sync\",\"owner\":\"computer:3\",\"method\":\"computeDiff\",\"args\":[[\"a\",\"b\",\"c\"],[\"a\",\"B\",\"c\"],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false},false],\"result\":{\"result\":{\"changes\":[{\"original\":[2,3],\"modified\":[2,3],\"inner\":[{\"original\":[2,1,2,2],\"modified\":[2,1,2,2]}]}],\"moves\":[],\"hitTimeout\":false},\"validity\":null,\"fallback\":\"error\"},\"errors\":[\"wasm failed\"],\"fakeOutcome\":{\"kind\":\"throws\",\"message\":\"wasm failed\"}}]}],[\"EditorWebWorker > diff fallback to the built-in algorithm > falls back when a verified package diff is invalid, but only checks when verifying\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"fallback\",\"method\":\"resolve\",\"args\":[\"advanced-external\"],\"interleaved\":false,\"resolverOutcome\":{\"kind\":\"returns\",\"computer\":3}},{\"t\":\"settle\",\"id\":2,\"result\":[\"computer\",3]},{\"t\":\"sync\",\"owner\":\"computer:3\",\"method\":\"computeDiff\",\"args\":[[\"a\",\"b\",\"c\"],[\"a\",\"B\",\"c\"],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false},true],\"result\":{\"result\":{\"changes\":[{\"original\":[2,3],\"modified\":[2,3],\"inner\":[{\"original\":[2,1,2,2],\"modified\":[2,1,2,2]}]}],\"moves\":[],\"hitTimeout\":false},\"validity\":\"valid\",\"fallback\":\"invalid\"},\"fakeOutcome\":{\"kind\":\"returns\",\"result\":{\"changes\":[],\"moves\":[],\"hitTimeout\":false}}},{\"t\":\"call\",\"id\":4,\"owner\":\"fallback\",\"method\":\"resolve\",\"args\":[\"advanced-external\"],\"interleaved\":false,\"resolverOutcome\":{\"kind\":\"returns\",\"computer\":5}},{\"t\":\"settle\",\"id\":4,\"result\":[\"computer\",5]},{\"t\":\"sync\",\"owner\":\"computer:5\",\"method\":\"computeDiff\",\"args\":[[\"a\",\"b\",\"c\"],[\"a\",\"B\",\"c\"],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false},false],\"result\":{\"result\":{\"changes\":[],\"moves\":[],\"hitTimeout\":false},\"validity\":null,\"fallback\":null},\"fakeOutcome\":{\"kind\":\"returns\",\"result\":{\"changes\":[],\"moves\":[],\"hitTimeout\":false}}}]}],[\"EditorWebWorker > diff fallback to the built-in algorithm > falls back when the package fails to load\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"fallback\",\"method\":\"resolve\",\"args\":[\"advanced-wasm\"],\"interleaved\":false,\"resolverOutcome\":{\"kind\":\"rejects\",\"message\":\"wasm load failed\"}},{\"t\":\"settle\",\"id\":2,\"result\":[\"computer\",3],\"errors\":[\"wasm load failed\"]},{\"t\":\"sync\",\"owner\":\"computer:3\",\"method\":\"computeDiff\",\"args\":[[\"a\",\"b\",\"c\"],[\"a\",\"B\",\"c\"],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false},false],\"result\":{\"result\":{\"changes\":[{\"original\":[2,3],\"modified\":[2,3],\"inner\":[{\"original\":[2,1,2,2],\"modified\":[2,1,2,2]}]}],\"moves\":[],\"hitTimeout\":false},\"validity\":null,\"fallback\":\"error\"},\"fakeOutcome\":null}]}],[\"EditorWebWorker > diff fallback to the built-in algorithm > diffs the model state after the backend has loaded\",{\"workerKinds\":{\"1\":\"normal\",\"2\":\"slow\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"sync\",\"owner\":\"worker:2\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#2-0\",1,[\"same\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:2\",\"method\":\"_getModel\",\"args\":[\"test:file#2-0\"],\"result\":[\"model\",2]},{\"t\":\"sync\",\"owner\":\"worker:2\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#2-1\",1,[\"same\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:2\",\"method\":\"_getModel\",\"args\":[\"test:file#2-1\"],\"result\":[\"model\",3]},{\"t\":\"call\",\"id\":4,\"owner\":\"worker:2\",\"method\":\"\$computeDiff\",\"args\":[\"test:file#2-0\",\"test:file#2-1\",{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false},\"advanced-wasm\",false],\"interleaved\":true},{\"t\":\"sync\",\"owner\":\"worker:2\",\"method\":\"\$acceptModelChanged\",\"args\":[\"test:file#2-1\",{\"changes\":[{\"range\":[\"R\",1,1,1,5],\"rangeOffset\":0,\"rangeLength\":4,\"text\":\"edited\"}],\"eol\":\"\\n\",\"versionId\":2,\"isUndoing\":false,\"isRedoing\":false}],\"result\":null},{\"t\":\"settle\",\"id\":4,\"result\":{\"identical\":false,\"quitEarly\":false,\"validity\":null,\"fallback\":null,\"changes\":[[1,2,1,2,[[1,1,1,5,1,1,1,7]]]],\"moves\":[]}}]}],[\"EditorWebWorker > diff fallback to the built-in algorithm > never falls back for the built-in algorithms\",{\"workerKinds\":{\"1\":\"normal\"},\"stubs\":[],\"steps\":[{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"\$acceptNewModel\",\"args\":[\"test:file#1-0\",1,[\"This is line one\",\"and this is line number two\",\"it is followed by #3\",\"and finished with the fourth.\"],\"\\n\"],\"result\":null},{\"t\":\"sync\",\"owner\":\"worker:1\",\"method\":\"_getModel\",\"args\":[\"test:file#1-0\"],\"result\":[\"model\",1]},{\"t\":\"call\",\"id\":2,\"owner\":\"fallback\",\"method\":\"resolve\",\"args\":[\"advanced\"],\"interleaved\":false,\"resolverOutcome\":{\"kind\":\"returns\",\"computer\":3}},{\"t\":\"settle\",\"id\":2,\"result\":[\"computer\",3]},{\"t\":\"sync\",\"owner\":\"computer:3\",\"method\":\"computeDiff\",\"args\":[[\"a\",\"b\",\"c\"],[\"a\",\"B\",\"c\"],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false},true],\"result\":null,\"fakeOutcome\":{\"kind\":\"throws\",\"message\":\"built-in failed\"},\"error\":\"built-in failed\"},{\"t\":\"call\",\"id\":4,\"owner\":\"fallback\",\"method\":\"resolve\",\"args\":[\"advanced\"],\"interleaved\":false,\"resolverOutcome\":{\"kind\":\"rejects\",\"message\":\"built-in load failed\"}},{\"t\":\"reject\",\"id\":4,\"error\":\"built-in load failed\"},{\"t\":\"call\",\"id\":6,\"owner\":\"fallback\",\"method\":\"resolve\",\"args\":[\"advanced\"],\"interleaved\":false,\"resolverOutcome\":{\"kind\":\"returns\",\"computer\":7}},{\"t\":\"settle\",\"id\":6,\"result\":[\"computer\",7]},{\"t\":\"sync\",\"owner\":\"computer:7\",\"method\":\"computeDiff\",\"args\":[[\"a\",\"b\",\"c\"],[\"a\",\"B\",\"c\"],{\"ignoreTrimWhitespace\":false,\"maxComputationTimeMs\":0,\"computeMoves\":false},true],\"result\":{\"result\":{\"changes\":[],\"moves\":[],\"hitTimeout\":false},\"validity\":\"invalid\",\"fallback\":null},\"fakeOutcome\":{\"kind\":\"returns\",\"result\":{\"changes\":[],\"moves\":[],\"hitTimeout\":false}}}]}]],\"skipped\":[]}";
final Map<String, Object?> _truth =
    (jsonDecode(_truthJson) as Map).cast<String, Object?>();

void main() {
  for (final Object? rawCase in (_truth['cases'] as List)) {
    final List<Object?> entry = rawCase as List<Object?>;
    final String name = entry[0] as String;
    test(name, () async {
      final _Runner runner = _Runner(
          name, (entry[1] as Map).cast<String, Object?>());
      await runner.run();
      expect(runner.mismatches, isEmpty,
          reason: '$name\n${runner.mismatches.join('\n')}');
    });
  }
}

// ===========================================================================
// Fake services for the real TextModel (same shim as batch844/846).
// ===========================================================================
class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

IDisposable _noopEvent(dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
    const _Noop();

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'plaintext';
}

class _LanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  void requestBasicLanguageFeatures(String languageId) {}
  @override
  void requestRichLanguageFeatures(String languageId) {}
  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _noopEvent;
  @override
  Event<String> get onDidRequestRichLanguageFeatures => _noopEvent;
  @override
  Event<void> get onDidChange => _noopEvent;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {
  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => _noopEvent;
  @override
  IDisposable registerConfiguration(
          String languageId, LanguageConfiguration configuration,
          [int? priority]) =>
      const _Noop();
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(languageId, LanguageConfiguration());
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

final _LanguageService _languageService = _LanguageService();
final _LanguageConfigurationService _languageConfigurationService =
    _LanguageConfigurationService();
final _InstantiationService _instantiationService = _InstantiationService();

// ===========================================================================
// Replay objects.
// ===========================================================================
class _ReplayWorker extends EditorWorker {
  _ReplayWorker(this.wid);
  final int wid;
}

/// The official `SlowBackendWorker` awaits a manually controlled promise in its
/// `_resolveLinesDiffComputer` override. In Dart this is the Completer; it is
/// completed when the recorded `settle` event for `$computeDiff` is reached,
/// i.e. exactly after the interleaved `$acceptModelChanged`.
class _SlowReplayWorker extends _ReplayWorker {
  _SlowReplayWorker(super.wid);
  final Completer<void> loaded = Completer<void>();

  @override
  FutureOr<ILinesDiffComputer> resolveLinesDiffComputer(String algorithm) async {
    await loaded.future;
    return DefaultLinesDiffComputer();
  }
}

/// Rebuilds the official `sinon.stub(...).returns({...diff, hitTimeout})`.
class _StubComputer extends DefaultLinesDiffComputer {
  _StubComputer({this.computeDiffHitTimeout, this.rawHitTimeout});
  final bool? computeDiffHitTimeout;
  final bool? rawHitTimeout;

  @override
  LinesDiff computeDiff(List<String> originalLines, List<String> modifiedLines,
      ILinesDiffComputerOptions options) {
    final LinesDiff d = super.computeDiff(originalLines, modifiedLines, options);
    return LinesDiff(d.changes, d.moves, computeDiffHitTimeout ?? d.hitTimeout);
  }

  @override
  ({LinesDiff diff, List<RangeMapping> rawChanges}) computeDiffWithRawChanges(
      List<String> originalLines, List<String> modifiedLines,
      ILinesDiffComputerOptions options) {
    final ({LinesDiff diff, List<RangeMapping> rawChanges}) r =
        super.computeDiffWithRawChanges(originalLines, modifiedLines, options);
    return (
      diff: LinesDiff(r.diff.changes, r.diff.moves,
          rawHitTimeout ?? r.diff.hitTimeout),
      rawChanges: r.rawChanges,
    );
  }
}

class _FakeComputer implements ILinesDiffComputer {
  _FakeComputer(this.outcome);
  final Map<String, Object?>? outcome;

  @override
  LinesDiff computeDiff(List<String> originalLines, List<String> modifiedLines,
      ILinesDiffComputerOptions options) {
    final Map<String, Object?>? o = outcome;
    if (o == null) {
      throw StateError('missing recorded fake outcome');
    }
    if (o['kind'] == 'throws') {
      throw _TestError(o['message'] as String);
    }
    return _linesDiffFromNorm(o['result']);
  }
}

class _CallOutcome {
  _CallOutcome({this.value, this.error});
  final Object? value;
  final Object? error;
}

class _TestError implements Exception {
  _TestError(this.message);
  final String message;
  @override
  String toString() => message;
}

class _StringDiffOptions implements IStringDiffOptions {
  _StringDiffOptions({required this.maxComputationTimeMs, this.computeRawChanges});
  @override
  final int maxComputationTimeMs;
  @override
  final bool? computeRawChanges;
}

class _TextEditImpl implements TextEdit {
  _TextEditImpl(this.range, this.text, this.eol);
  @override
  IRange range;
  @override
  String text;
  @override
  int? eol;
}

class _ModelContentChange implements IModelContentChange {
  _ModelContentChange(this.range, this.rangeOffset, this.rangeLength, this.text);
  @override
  final IRange range;
  @override
  final int rangeOffset;
  @override
  final int rangeLength;
  @override
  final String text;
}

class _ModelChangedEvent implements IModelChangedEvent {
  _ModelChangedEvent({
    required this.changes,
    required this.eol,
    required this.versionId,
    required this.isUndoing,
    required this.isRedoing,
  });
  @override
  final List<IModelContentChange> changes;
  @override
  final String eol;
  @override
  final int versionId;
  @override
  final bool isUndoing;
  @override
  final bool isRedoing;
}

// ===========================================================================
// Normalization helpers (must mirror _batch848_truth.cjs).
// ===========================================================================
Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is bool || v is String) return v;
  if (v is num) {
    if (v is double) {
      if (v.isNaN) return 'NaN';
      if (v == double.infinity) return 'Infinity';
      if (v == double.negativeInfinity) return '-Infinity';
    }
    return v;
  }
  if (v is TextEdit) return _textEditNorm(v);
  if (v is Range) {
    return <Object?>[
      'R', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn,
    ];
  }
  if (v is Position) return <Object?>['P', v.lineNumber, v.column];
  if (v is List) return v.map(_norm).toList();
  if (v is Map) {
    return v.map((Object? k, Object? val) =>
        MapEntry<String, Object?>(k.toString(), _norm(val)));
  }
  return v.toString();
}

Map<String, Object?> _textEditNorm(TextEdit e) {
  final Map<String, Object?> o = <String, Object?>{
    'range': _norm(e.range),
    'text': e.text,
  };
  if (e.eol != null) o['eol'] = e.eol;
  return o;
}

Object? _canon(Object? v) {
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    final Map<String, Object?> out = <String, Object?>{};
    for (final String k in keys) {
      out[k] = _canon(v[k]);
    }
    return out;
  }
  if (v is List) return v.map(_canon).toList();
  return v;
}

int _intFrom(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toInt();
  if (v == 'MAX_VALUE') return 0x7FFFFFFFFFFFFFFF;
  throw StateError('not an integer: $v');
}

IPosition _positionFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Position(_intFrom(l[1]), _intFrom(l[2]));
}

IRange _rangeFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Range(_intFrom(l[1]), _intFrom(l[2]), _intFrom(l[3]), _intFrom(l[4]));
}

List<TextEdit> _editsFrom(Object? v) {
  return (v as List).map((Object? raw) {
    final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
    final Object? eol = m['eol'];
    return _TextEditImpl(_rangeFrom(m['range']), m['text'] as String,
        eol == null ? null : _intFrom(eol));
  }).toList();
}

IStringDiffOptions _stringDiffOptions(Object? v) {
  final Map<String, Object?> m = (v as Map).cast<String, Object?>();
  return _StringDiffOptions(
    maxComputationTimeMs: _intFrom(m['maxComputationTimeMs']),
    computeRawChanges: m['computeRawChanges'] as bool?,
  );
}

IDocumentDiffProviderOptions _diffOptions(Object? v) {
  final Map<String, Object?> m = (v as Map).cast<String, Object?>();
  return IDocumentDiffProviderOptions(
    ignoreTrimWhitespace: m['ignoreTrimWhitespace'] as bool,
    maxComputationTimeMs: _intFrom(m['maxComputationTimeMs']),
    computeMoves: m['computeMoves'] as bool,
    extendToSubwords: m['extendToSubwords'] as bool? ?? false,
  );
}

ILinesDiffComputerOptions _linesDiffOptions(Object? v) {
  final Map<String, Object?> m = (v as Map).cast<String, Object?>();
  return ILinesDiffComputerOptions(
    ignoreTrimWhitespace: m['ignoreTrimWhitespace'] == true,
    maxComputationTimeMs: _intFrom(m['maxComputationTimeMs']),
    computeMoves: m['computeMoves'] == true,
    extendToSubwords: m['extendToSubwords'] as bool?,
  );
}

WordDefinition _wordDefinition(String source, String flags) {
  return WordDefinition(RegExp(
    source,
    caseSensitive: !flags.contains('i'),
    multiLine: flags.contains('m'),
    dotAll: flags.contains('s'),
    unicode: flags.contains('u'),
  ));
}

IModelChangedEvent _modelChangedEvent(Object? v) {
  final Map<String, Object?> m = (v as Map).cast<String, Object?>();
  return _ModelChangedEvent(
    changes: (m['changes'] as List).map((Object? c) {
      final Map<String, Object?> cm = (c as Map).cast<String, Object?>();
      return _ModelContentChange(_rangeFrom(cm['range']),
          _intFrom(cm['rangeOffset']), _intFrom(cm['rangeLength']),
          cm['text'] as String);
    }).toList(),
    eol: m['eol'] as String,
    versionId: _intFrom(m['versionId']),
    isUndoing: m['isUndoing'] as bool,
    isRedoing: m['isRedoing'] as bool,
  );
}

Map<String, Object?> _rangeMappingNorm(RangeMapping rm) => <String, Object?>{
      'original': <Object?>[
        rm.originalRange.startLineNumber,
        rm.originalRange.startColumn,
        rm.originalRange.endLineNumber,
        rm.originalRange.endColumn,
      ],
      'modified': <Object?>[
        rm.modifiedRange.startLineNumber,
        rm.modifiedRange.startColumn,
        rm.modifiedRange.endLineNumber,
        rm.modifiedRange.endColumn,
      ],
    };

Map<String, Object?> _detailedNorm(DetailedLineRangeMapping m) =>
    <String, Object?>{
      'original': <Object?>[
        m.original.startLineNumber,
        m.original.endLineNumberExclusive,
      ],
      'modified': <Object?>[
        m.modified.startLineNumber,
        m.modified.endLineNumberExclusive,
      ],
      'inner': m.innerChanges == null
          ? null
          : m.innerChanges!.map(_rangeMappingNorm).toList(),
    };

Map<String, Object?> _lineDiffNorm(LinesDiff d) => <String, Object?>{
      'changes': d.changes.map(_detailedNorm).toList(),
      'moves': d.moves
          .map((m) => <String, Object?>{
                'original': <Object?>[
                  m.lineRangeMapping.original.startLineNumber,
                  m.lineRangeMapping.original.endLineNumberExclusive,
                ],
                'modified': <Object?>[
                  m.lineRangeMapping.modified.startLineNumber,
                  m.lineRangeMapping.modified.endLineNumberExclusive,
                ],
                'changes': m.changes.map(_detailedNorm).toList(),
              })
          .toList(),
      'hitTimeout': d.hitTimeout,
    };

Map<String, Object?> _linesDiffWithFallbackNorm(ILinesDiffWithFallback r) =>
    <String, Object?>{
      'result': _lineDiffNorm(r.result),
      'validity': r.validity,
      'fallback': r.fallback,
    };

List<Object?> _lineChangeNorm(dynamic c) => <Object?>[
      c.$1,
      c.$2,
      c.$3,
      c.$4,
      c.$5 == null
          ? null
          : (c.$5 as List<Object?>).map((dynamic x) => <Object?>[
                x.$1, x.$2, x.$3, x.$4, x.$5, x.$6, x.$7, x.$8,
              ]).toList(),
    ];

Map<String, Object?> _diffResultNorm(IDiffComputationResult r) =>
    <String, Object?>{
      'identical': r.identical,
      'quitEarly': r.quitEarly,
      'validity': r.validity,
      'fallback': r.fallback,
      'changes': r.changes.map(_lineChangeNorm).toList(),
      'moves': r.moves
          .map((m) => <Object?>[
                m.$1, m.$2, m.$3, m.$4,
                m.$5.map(_lineChangeNorm).toList(),
              ])
          .toList(),
    };

RangeMapping _rangeMappingFromNorm(Object? v) {
  final Map<String, Object?> m = (v as Map).cast<String, Object?>();
  final List<Object?> o = m['original'] as List<Object?>;
  final List<Object?> mo = m['modified'] as List<Object?>;
  return RangeMapping(
    Range(_intFrom(o[0]), _intFrom(o[1]), _intFrom(o[2]), _intFrom(o[3])),
    Range(_intFrom(mo[0]), _intFrom(mo[1]), _intFrom(mo[2]), _intFrom(mo[3])),
  );
}

DetailedLineRangeMapping _detailedFromNorm(Object? v) {
  final Map<String, Object?> m = (v as Map).cast<String, Object?>();
  final List<Object?> o = m['original'] as List<Object?>;
  final List<Object?> mo = m['modified'] as List<Object?>;
  final List<RangeMapping>? inner = m['inner'] == null
      ? null
      : (m['inner'] as List).map(_rangeMappingFromNorm).toList();
  return DetailedLineRangeMapping(
    LineRange(_intFrom(o[0]), _intFrom(o[1])),
    LineRange(_intFrom(mo[0]), _intFrom(mo[1])),
    inner,
  );
}

LinesDiff _linesDiffFromNorm(Object? v) {
  final Map<String, Object?> m = (v as Map).cast<String, Object?>();
  return LinesDiff(
    (m['changes'] as List).map(_detailedFromNorm).toList(),
    <Never>[],
    m['hitTimeout'] as bool,
  );
}

// ===========================================================================
// Replay runner.
// ===========================================================================
class _Runner {
  _Runner(this.name, this.data);

  final String name;
  final Map<String, Object?> data;
  final List<String> mismatches = <String>[];

  final Map<int, Object?> objects = <int, Object?>{};
  final Map<int, _ReplayWorker> workers = <int, _ReplayWorker>{};
  final Map<int, Map<String, Object?>> _callSteps =
      <int, Map<String, Object?>>{};
  final Map<int, Future<_CallOutcome>> _pending =
      <int, Future<_CallOutcome>>{};
  final Map<int, int> _errStart = <int, int>{};
  final Map<int, LinesDiffWithFallbackComputer> _computers =
      <int, LinesDiffWithFallbackComputer>{};
  final List<String> _errors = <String>[];

  List<Object?> get _steps => (data['steps'] as List).cast<Object?>();

  Future<void> run() async {
    final DefaultLinesDiffComputer Function() prevFactory =
        defaultLinesDiffComputerFactory;
    bool? computeDiffHitTimeout;
    bool? rawHitTimeout;
    final List<Object?> stubs =
        (data['stubs'] as List?)?.cast<Object?>() ?? <Object?>[];
    for (final Object? raw in stubs) {
      final Map<String, Object?> s = (raw as Map).cast<String, Object?>();
      final String method = s['method'] as String;
      final Map<String, Object?> returns =
          (s['returns'] as Map).cast<String, Object?>();
      if (method == 'computeDiff') {
        computeDiffHitTimeout = returns['hitTimeout'] as bool?;
      } else if (method == 'computeDiffWithRawChanges') {
        rawHitTimeout =
            (returns['diff'] as Map)['hitTimeout'] as bool?;
      }
    }
    if (stubs.isNotEmpty) {
      defaultLinesDiffComputerFactory = () => _StubComputer(
            computeDiffHitTimeout: computeDiffHitTimeout,
            rawHitTimeout: rawHitTimeout,
          );
    }
    final void Function(Object?) prevHandler =
        errorHandler.getUnexpectedErrorHandler();
    setUnexpectedErrorHandler((Object? e) => _errors.add(getErrorMessage(e)));
    try {
      for (final Object? raw in _steps) {
        await _runStep((raw as Map).cast<String, Object?>());
      }
    } finally {
      defaultLinesDiffComputerFactory = prevFactory;
      setUnexpectedErrorHandler(prevHandler);
    }
  }

  Future<void> _runStep(Map<String, Object?> step) async {
    final String type = step['t'] as String;
    if (type == 'sync') {
      final int errStart = _errors.length;
      Object? actual;
      String? error;
      try {
        actual = _invokeSync(step);
      } catch (e) {
        error = getErrorMessage(e);
      }
      final String? expectedError = step['error'] as String?;
      if (expectedError != null) {
        if (error == null) {
          _fail('${step['owner']}.${step['method']}: expected error '
              '"$expectedError" but the call succeeded');
        } else if (error != expectedError) {
          _fail('${step['owner']}.${step['method']}: error mismatch: '
              'expected "$expectedError" got "$error"');
        }
      } else if (error != null) {
        _fail('${step['owner']}.${step['method']}: unexpected error "$error"');
      } else {
        _compare(step, actual, step['result']);
      }
      _compareErrors(errStart, step['errors']);
      return;
    }

    if (type == 'call') {
      final int id = step['id'] as int;
      _callSteps[id] = step;
      _errStart[id] = _errors.length;
      final Future<Object?> f =
          Future<Object?>.sync(() => _invokeAsync(step));
      final Completer<_CallOutcome> completer = Completer<_CallOutcome>();
      // Listen immediately so a rejection is never reported as an unhandled
      // async error before the recorded settle/reject event is replayed.
      f.then((Object? v) => completer.complete(_CallOutcome(value: v)),
          onError: (Object e, StackTrace st) =>
              completer.complete(_CallOutcome(error: e)));
      _pending[id] = completer.future;
      return;
    }

    // settle / reject
    final int id = step['id'] as int;
    final Map<String, Object?>? call = _callSteps[id];
    final Future<_CallOutcome>? future = _pending.remove(id);
    final int errStart = _errStart.remove(id) ?? _errors.length;
    if (call == null || future == null) {
      _fail('settle/reject without matching call: $id');
      return;
    }
    final String callOwner = call['owner'] as String;
    final String callMethod = call['method'] as String;
    if (callOwner.startsWith('worker:')) {
      final int wid = int.parse(callOwner.substring('worker:'.length));
      final _ReplayWorker? w = workers[wid];
      if (w is _SlowReplayWorker && !w.loaded.isCompleted) {
        w.loaded.complete();
      }
    }

    if (type == 'reject') {
      final String expected = step['error'] as String;
      final _CallOutcome outcome = await future;
      final String? actualError = outcome.error == null
          ? null
          : getErrorMessage(outcome.error);
      if (actualError == null) {
        _fail('$callOwner.$callMethod: expected rejection "$expected" '
            'but the call resolved');
      } else if (actualError != expected) {
        _fail('$callOwner.$callMethod: rejection mismatch: '
            'expected "$expected" got "$actualError"');
      }
      _compareErrors(errStart, step['errors']);
      return;
    }

    final _CallOutcome outcome = await future;
    if (outcome.error != null) {
      _fail('$callOwner.$callMethod: unexpected rejection '
          '"${getErrorMessage(outcome.error)}"');
      _compareErrors(errStart, step['errors']);
      return;
    }
    Object? actual = outcome.value;
    if (callOwner == 'fallback' && callMethod == 'resolve') {
      final List<Object?> expected = (step['result'] as List).cast<Object?>();
      if (expected.isNotEmpty && expected[0] == 'computer') {
        final int cid = expected[1] as int;
        _computers[cid] = actual as LinesDiffWithFallbackComputer;
        actual = <Object?>['computer', cid];
      }
    }
    _compare(step, actual, step['result']);
    _compareErrors(errStart, step['errors']);
  }

  void _compare(Map<String, Object?> step, Object? actual, Object? expected) {
    final String a = jsonEncode(_canon(_norm(actual)));
    final String e = jsonEncode(_canon(expected));
    if (a != e) {
      _fail('${step['owner']}.${step['method']} mismatch:\n'
          '  expected: $e\n'
          '  actual:   $a');
    }
  }

  void _compareErrors(int start, Object? expected) {
    final List<String> expectedList =
        (expected as List?)?.cast<String>() ?? <String>[];
    final List<String> actualList = _errors.sublist(start);
    if (jsonEncode(actualList) != jsonEncode(expectedList)) {
      _fail('onUnexpectedError mismatch:\n'
          '  expected: ${jsonEncode(expectedList)}\n'
          '  actual:   ${jsonEncode(actualList)}');
    }
  }

  void _fail(String message) {
    mismatches.add(message);
  }

  _ReplayWorker _worker(int wid) {
    return workers.putIfAbsent(wid, () {
      final Map<String, Object?> kinds =
          (data['workerKinds'] as Map?)?.cast<String, Object?>() ??
              <String, Object?>{};
      final String kind = (kinds[wid.toString()] as String?) ?? 'normal';
      return kind == 'slow'
          ? _SlowReplayWorker(wid)
          : _ReplayWorker(wid);
    });
  }

  // -------------------------------------------------------------------------
  // Sync steps.
  // -------------------------------------------------------------------------
  Object? _invokeSync(Map<String, Object?> step) {
    final String owner = step['owner'] as String;
    final String method = step['method'] as String;
    final List<Object?> args = (step['args'] as List).cast<Object?>();

    if (owner == 'helper' && method == 'createTextModel') {
      final TextModel m = TextModel(
        args[0] as String,
        'plaintext',
        TextModel.DEFAULT_CREATION_OPTIONS,
        undoRedoService:
            UndoRedoService(_DialogService(), _NotificationService()),
        languageService: _languageService,
        languageConfigurationService: _languageConfigurationService,
        instantiationService: _instantiationService,
      );
      final int id = ((step['result'] as List)[1]) as int;
      objects[id] = m;
      return <Object?>['textModel', id];
    }

    if (owner.startsWith('model:')) {
      final int mid = int.parse(owner.substring('model:'.length));
      final ICommonModel model = objects[mid] as ICommonModel;
      switch (method) {
        case 'offsetAt':
          return model.offsetAt(_positionFrom(args[0]));
        case 'positionAt':
          return model.positionAt(_intFrom(args[0]));
        case 'getValue':
          return model.getValue();
        case 'getValueInRange':
          return model.getValueInRange(_rangeFrom(args[0]));
        case 'words':
          final String flags = args[1] as String;
          return model.words(
              _wordDefinition(args[0] as String, flags)).toList();
      }
      throw StateError('unknown model method: $method');
    }

    if (owner == 'StringEdit' && method == 'fromJson') {
      final List<ISerializedStringReplacement> data =
          (args[0] as List).map((Object? raw) {
        final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
        return ISerializedStringReplacement(m['txt'] as String,
            _intFrom(m['pos']), _intFrom(m['len']));
      }).toList();
      final StringEdit se = StringEdit.fromJson(data);
      final int id = ((step['result'] as List)[1]) as int;
      objects[id] = se;
      return <Object?>['stringEdit', id];
    }

    if (owner.startsWith('stringEdit:')) {
      final int sid = int.parse(owner.substring('stringEdit:'.length));
      final StringEdit se = objects[sid] as StringEdit;
      if (method == 'apply') return se.apply(args[0] as String);
      throw StateError('unknown StringEdit method: $method');
    }

    if (owner.startsWith('textModel:')) {
      final int tid = int.parse(owner.substring('textModel:'.length));
      final TextModel m = objects[tid] as TextModel;
      switch (method) {
        case 'applyEdits':
          m.applyEditsWithResult((args[0] as List).map((Object? raw) {
            final Map<String, Object?> em =
                (raw as Map).cast<String, Object?>();
            return ISingleEditOperation(
                _rangeFrom(em['range']), em['text'] as String);
          }).toList());
          return null;
        case 'getValue':
          return m.getValue();
      }
      throw StateError('unknown textModel method: $method');
    }

    if (owner.startsWith('worker:')) {
      final int wid = int.parse(owner.substring('worker:'.length));
      final _ReplayWorker w = _worker(wid);
      switch (method) {
        case r'$acceptNewModel':
          w.$acceptNewModel(RawModelData(
            url: args[0] as String,
            versionId: _intFrom(args[1]),
            lines: (args[2] as List).cast<String>(),
            EOL: args[3] as String,
          ));
          return null;
        case r'$acceptModelChanged':
          w.$acceptModelChanged(args[0] as String, _modelChangedEvent(args[1]));
          return null;
        case r'$acceptRemovedModel':
          w.$acceptRemovedModel(args[0] as String);
          return null;
        case '_getModel':
          final ICommonModel? m = w.getModel(args[0] as String);
          if (m == null) return null;
          final int id = ((step['result'] as List)[1]) as int;
          objects[id] = m;
          return <Object?>['model', id];
        case r'$computeHumanReadableDiff':
          final List<TextEdit> res = w.$computeHumanReadableDiff(
              args[0] as String,
              _editsFrom(args[1]),
              _linesDiffOptions(args[2]));
          return <String, Object?>{
            'edits': _norm(res),
            'mapped': res
                .map((TextEdit e) => <String, Object?>{
                      'range': (Range.lift(e.range) as Range).toString(),
                      'text': e.text,
                    })
                .toList(),
          };
      }
      throw StateError('unknown sync worker method: $method');
    }

    if (owner.startsWith('computer:')) {
      final int cid = int.parse(owner.substring('computer:'.length));
      final LinesDiffWithFallbackComputer computer = _computers[cid]!;
      final ILinesDiffWithFallback r = computer(
        (args[0] as List).cast<String>(),
        (args[1] as List).cast<String>(),
        _linesDiffOptions(args[2]),
        args[3] == true,
      );
      return _linesDiffWithFallbackNorm(r);
    }

    throw StateError('unknown sync step: $owner.$method');
  }

  // -------------------------------------------------------------------------
  // Async steps.
  // -------------------------------------------------------------------------
  Future<Object?> _invokeAsync(Map<String, Object?> step) {
    final String owner = step['owner'] as String;
    final String method = step['method'] as String;
    final List<Object?> args = (step['args'] as List).cast<Object?>();

    if (owner == 'fallback' && method == 'resolve') {
      final String algorithm = args[0] as String;
      final Map<String, Object?>? ro =
          (step['resolverOutcome'] as Map?)?.cast<String, Object?>();
      if (ro == null) {
        throw StateError('missing recorded resolverOutcome');
      }
      FutureOr<ILinesDiffComputer> Function(String) resolver;
      if (ro['kind'] == 'rejects') {
        final String message = ro['message'] as String;
        resolver = (String a) =>
            Future<ILinesDiffComputer>.error(_TestError(message));
      } else {
        final int cid = ro['computer'] as int;
        final _FakeComputer fake = _FakeComputer(_fakeOutcomeOf(cid));
        resolver = (String a) => fake;
      }
      return resolveLinesDiffComputerWithFallback(algorithm, resolver);
    }

    if (owner.startsWith('worker:')) {
      final int wid = int.parse(owner.substring('worker:'.length));
      final _ReplayWorker w = _worker(wid);
      switch (method) {
        case r'$computeStringDiff':
          return w
              .$computeStringDiff(
                args[0] as String,
                args[1] as String,
                _stringDiffOptions(args[2]),
                args[3] as String,
              )
              .then((r) => <String, Object?>{
                    'edit': r.edit
                        .map((ISerializedStringReplacement e) => e.toJson())
                        .toList(),
                    'isCoarse': r.isCoarse,
                  });
        case r'$computeDiff':
          return w
              .$computeDiff(
                args[0] as String,
                args[1] as String,
                _diffOptions(args[2]),
                args[3] as String,
                args[4] as bool,
              )
              .then((IDiffComputationResult? r) =>
                  r == null ? null : _diffResultNorm(r));
        case r'$computeMoreMinimalEdits':
          return w
              .$computeMoreMinimalEdits(
                args[0] as String,
                _editsFrom(args[1]),
                args[2] as bool,
              )
              .then((List<TextEdit> r) => _norm(r));
        case r'$textualSuggest':
          return w
              .$textualSuggest(
                (args[0] as List).cast<String>(),
                args[1] as String?,
                args[2] as String,
                args[3] as String,
              )
              .then((r) => r == null
                  ? null
                  : <String, Object?>{
                      'words': r.words,
                      'duration': 'number',
                    });
      }
      throw StateError('unknown async worker method: $method');
    }

    throw StateError('unknown async step: $owner.$method');
  }

  Map<String, Object?>? _fakeOutcomeOf(int cid) {
    for (final Object? raw in _steps) {
      final Map<String, Object?> s = (raw as Map).cast<String, Object?>();
      if (s['owner'] == 'computer:$cid' && s['fakeOutcome'] != null) {
        return (s['fakeOutcome'] as Map).cast<String, Object?>();
      }
    }
    return null;
  }
}

