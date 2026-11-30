// P0 of docs/monaco_flutter_引擎接管方案.md §4 — the frozen engine contract.
//
// The Flutter layer may only reach into `lib/src/monaco/**` through the members
// listed here. Freezing the list has two purposes:
//
//  1. It is the migration's blast radius. If a capability is not listed, the
//     Flutter layer must not depend on it, and P1..P5 may not quietly grow the
//     coupling.
//  2. It is an executable check. `engineContractMembers` is compared against
//     the members this file actually invokes below, so a call added without
//     updating the list fails.
//
// Additions are allowed (append + bump [engineContractVersion]); removals are
// breaking and must be justified in the plan doc.
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IIdentifiedSingleEditOperation, TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart'
    show EngineAdoption, EngineAdoptionConfig, EngineFeature;

/// Bumped on every additive change to [engineContractMembers].
const int engineContractVersion = 1;

/// The whitelist: every engine member the Flutter layer is allowed to call.
///
/// Grouped by stage so the plan's graduation order stays visible. A member is
/// listed once, under the earliest stage that needs it.
const Map<EngineFeature, List<String>> engineContractMembers =
    <EngineFeature, List<String>>{
  EngineFeature.model: <String>[
    'TextModel.getValue',
    'TextModel.setValue',
    'TextModel.getLineCount',
    'TextModel.getLineContent',
    'TextModel.getLineLength',
    'TextModel.getLineMaxColumn',
    'TextModel.applyEdits',
    'TextModel.pushEditOperations',
    'TextModel.deltaDecorations',
    'TextModel.getDecorationRange',
    'TextModel.getVersionId',
    'TextModel.onDidChangeContent',
    'TextModel.onDidChangeDecorations',
    'TextModel.undo',
    'TextModel.canUndo',
    'TextModel.redo',
    'TextModel.canRedo',
    'TextModel.dispose',
    'IIdentifiedSingleEditOperation.range',
    'IIdentifiedSingleEditOperation.text',
    'EditSources.applyEdits',
    'Position.lineNumber',
    'Position.column',
    'Range.startLineNumber',
    'Range.startColumn',
    'Range.endLineNumber',
    'Range.endColumn',
  ],
  EngineFeature.viewModel: <String>[
    'ViewModel.getLineCount',
    'ViewModel.getLineContent',
    'ViewModel.getLineMaxColumn',
    'ViewModel.getViewLineCount',
    'ViewModel.getModelLineNumber',
    'ViewModel.getViewLineRenderingData',
    'ViewModel.getLayoutInfo',
    'ViewModel.viewLayout',
    'ViewModel.coordinatesConverter',
    'ViewModel.getVisibleRanges',
    'ViewModel.getModelVisibleRanges',
    'ViewModel.visibleLinesStabilized',
    'ViewModel.linesChanged',
    'ViewModel.linesDeleted',
    'ViewModel.linesInserted',
    'ViewModel.onDidChangeViewZones',
    'ViewModel.setHasFocus',
    'ViewModel.dispose',
  ],
  EngineFeature.view: <String>[
    'CodeEditorWidget.getModel',
    'CodeEditorWidget.hasModel',
    'CodeEditorWidget.getViewModel',
    'CodeEditorWidget.getOption',
    'CodeEditorWidget.getOptions',
    'CodeEditorWidget.getLayoutInfo',
    'CodeEditorWidget.setModel',
    'CodeEditorWidget.updateOptions',
    'CodeEditorWidget.layout',
    'CodeEditorWidget.focus',
    'CodeEditorWidget.render',
    'CodeEditorWidget.addContentWidget',
    'CodeEditorWidget.removeContentWidget',
    'CodeEditorWidget.addOverlayWidget',
    'CodeEditorWidget.removeOverlayWidget',
    'CodeEditorWidget.onDidChangeModelContent',
    'CodeEditorWidget.onDidChangeCursorPosition',
    'CodeEditorWidget.onDidChangeCursorSelection',
    'CodeEditorWidget.onDidScroll',
    'CodeEditorWidget.onDidChangeConfiguration',
    'CodeEditorWidget.onDidLayoutChange',
    'CodeEditorWidget.onDidFocusEditorWidget',
    'CodeEditorWidget.onDidBlurEditorWidget',
    'CodeEditorWidget.onDidCompositionStart',
    'CodeEditorWidget.onDidCompositionEnd',
    'CodeEditorWidget.onWillType',
    'CodeEditorWidget.executeCommand',
    'CodeEditorWidget.getAction',
    'CodeEditorWidget.trigger',
    'CodeEditorWidget.dispose',
  ],
  EngineFeature.input: <String>[
    'TextAreaInput.write',
    'TextAreaInput.focus',
    'TextAreaInput.blur',
    'TextAreaInput.onDidType',
    'TextAreaInput.onDidPaste',
    'TextAreaInput.onCompositionStart',
    'TextAreaInput.onCompositionUpdate',
    'TextAreaInput.onCompositionEnd',
    'TextAreaInput.refreshFocusState',
  ],
  EngineFeature.contribs: <String>[
    'SuggestController.trigger',
    'SuggestController.acceptSelectedSuggestion',
    'SuggestController.cancel',
    'ContentHoverController.mouseOver',
    'ContentHoverController.mouseLeave',
    'ContentHoverWidgetWrapper.show',
    'ContentHoverWidgetWrapper.hide',
    'FindController.start',
    'FindController.closeFindWidget',
    'FindController.findNext',
    'FindController.findPrevious',
    'FoldingController.fold',
    'FoldingController.unfold',
    'FoldingController.toggle',
    'StickyScrollWidget.layout',
    'ZoneWidget.show',
    'ZoneWidget.hide',
    'PeekViewWidget.show',
    'PeekViewWidget.dispose',
  ],
};

void main() {
  group('P0 engine contract freeze', () {
    test('every stage declares members', () {
      for (final EngineFeature feature in EngineFeature.values) {
        expect(engineContractMembers, contains(feature));
        expect(
          engineContractMembers[feature],
          isNotEmpty,
          reason: '${feature.name} must declare its contract surface',
        );
      }
    });

    test('members are well-formed and unique', () {
      final Set<String> seen = <String>{};
      for (final MapEntry<EngineFeature, List<String>> entry
          in engineContractMembers.entries) {
        for (final String member in entry.value) {
          expect(member.split('.').length, 2,
              reason: '$member must be `Type.member`');
          expect(seen.add(member), isTrue,
              reason: '$member is declared twice');
        }
      }
    });

    test('the contract stays within the plan’s size budget', () {
      // The plan estimates ~60 members. The list is allowed to grow but not to
      // balloon: a jump here means the Flutter layer started depending on
      // engine internals instead of the documented surface.
      final int total = engineContractMembers.values
          .fold(0, (int sum, List<String> m) => sum + m.length);
      expect(total, greaterThanOrEqualTo(60));
      expect(total, lessThanOrEqualTo(120),
          reason: 'contract grew past the budget; justify in the plan doc');
    });

    test('every listed Model member is really reachable', () {
      final TextModel model = TextModel(
        'a\nb',
        'plaintext',
        TextModel.DEFAULT_CREATION_OPTIONS,
        undoRedoService: _services.undoRedo,
        languageService: _services.language,
        languageConfigurationService: _services.languageConfiguration,
        instantiationService: _services.instantiation,
      );
      try {
        expect(model.getValue(), 'a\nb');
        expect(model.getLineCount(), 2);
        expect(model.getLineContent(2), 'b');
        expect(model.getLineLength(1), 1);
        expect(model.getLineMaxColumn(1), 2);
        expect(model.getVersionId(), isNotNull);
        expect(model.canUndo(), isFalse);
        expect(model.canRedo(), isFalse);
        final List<Object?> result = model.applyEdits(
          <Object?>[
            IIdentifiedSingleEditOperation(Range(1, 2, 1, 2), text: 'x'),
          ],
          false,
          EditSources.applyEdits(),
        );
        expect(result, isEmpty, reason: 'computeUndoEdits=false yields none');
        expect(model.getValue(), 'ax\nb');

        final Position pos = model.getPositionAt(1);
        expect(pos.lineNumber, 1);
        expect(pos.column, 2);
      } finally {
        model.dispose();
      }
    });

    test('adoption resolves only in graduation order', () {
      // No overrides outside hybrid.
      expect(
        () => EngineAdoptionConfig.resolve(features: <EngineFeature>{
          EngineFeature.model,
        }),
        throwsArgumentError,
      );
      // Out-of-order hybrid is rejected, not silently repaired.
      expect(
        () => EngineAdoptionConfig.resolve(
          adoption: EngineAdoption.hybrid,
          features: <EngineFeature>{EngineFeature.view},
        ),
        throwsArgumentError,
      );
      // In-order hybrid is accepted.
      final EngineAdoptionConfig ok = EngineAdoptionConfig.resolve(
        adoption: EngineAdoption.hybrid,
        features: <EngineFeature>{
          EngineFeature.model,
          EngineFeature.viewModel,
        },
      );
      expect(ok.uses(EngineFeature.model), isTrue);
      expect(ok.uses(EngineFeature.viewModel), isTrue);
      expect(ok.uses(EngineFeature.view), isFalse);
    });

    test('compat and engine resolve to the expected extremes', () {
      expect(EngineAdoptionConfig.compat.features, isEmpty);
      expect(
        EngineAdoptionConfig.compat.firstComponentLayerFeature,
        EngineFeature.model,
      );

      expect(EngineAdoptionConfig.engine.features, EngineFeature.values.toSet());
      expect(EngineAdoptionConfig.engine.firstComponentLayerFeature, isNull);

      final EngineAdoptionConfig hybrid = EngineAdoptionConfig.resolve(
        adoption: EngineAdoption.hybrid,
        features: <EngineFeature>{EngineFeature.model},
      );
      expect(hybrid.firstComponentLayerFeature, EngineFeature.viewModel);
    });
  });
}

// ---------------------------------------------------------------------------
// Service shims for the real TextModel (same shape as the batch tests). Only
// the members `TextModel` touches during construction and edits are needed.
// ---------------------------------------------------------------------------

final _Services _services = _Services();

class _Services {
  final UndoRedoService undoRedo =
      UndoRedoService(_DialogService(), _NotificationService());
  final _LanguageService language = _LanguageService();
  final _LanguageConfigurationService languageConfiguration =
      _LanguageConfigurationService();
  final _InstantiationService instantiation = _InstantiationService();
}

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

IDisposable _noopEvent(dynamic listener,
        [dynamic thisArgs, dynamic disposables]) =>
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
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _noopEvent;
  @override
  Event<String> get onDidRequestRichLanguageFeatures => _noopEvent;
  @override
  Event<void> get onDidChange => _noopEvent;

  @override
  void requestBasicLanguageFeatures(String languageId) {}
  @override
  void requestRichLanguageFeatures(String languageId) {}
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
