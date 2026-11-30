import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding.dart'
    as folding;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_ranges.dart'
    as fr;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_model.dart'
    as fm;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/indent_range_provider.dart'
    as irp;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    as sel;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;

void main() {
  group('folding.ts (1:1)', () {
    group('toSelectedLines', () {
      test('null / empty selections -> startsInside always false', () {
        expect(folding.toSelectedLines(null).startsInside(1, 10), isFalse);
        expect(
            folding.toSelectedLines(<sel.Selection>[]).startsInside(1, 10), isFalse);
      });

      test('non-empty selections check startLineNumber within [start,end]', () {
        final folding.SelectedLines lines = folding.toSelectedLines(<sel.Selection>[
          sel.Selection(3, 1, 3, 1),
          sel.Selection(7, 1, 7, 1),
        ]);
        expect(lines.startsInside(1, 5), isTrue); // line 3
        expect(lines.startsInside(4, 6), isFalse);
        expect(lines.startsInside(7, 8), isTrue); // line 7
        expect(lines.startsInside(8, 9), isFalse);
        expect(lines.startsInside(3, 3), isTrue); // boundaries inclusive
      });
    });

    group('foldingArgumentsConstraint', () {
      test('accepts undefined / valid argument shapes', () {
        expect(folding.foldingArgumentsConstraint(null), isTrue);
        expect(folding.foldingArgumentsConstraint(<String, Object?>{}), isTrue);
        expect(
          folding.foldingArgumentsConstraint(<String, Object?>{
            'levels': 2,
            'direction': 'up',
            'selectionLines': <num>[1, 2],
          }),
          isTrue,
        );
      });

      test('rejects wrong types', () {
        expect(folding.foldingArgumentsConstraint(42), isFalse);
        expect(
          folding.foldingArgumentsConstraint(<String, Object?>{'levels': 'x'}),
          isFalse,
        );
        expect(
          folding.foldingArgumentsConstraint(<String, Object?>{'direction': 1}),
          isFalse,
        );
        expect(
          folding.foldingArgumentsConstraint(<String, Object?>{'selectionLines': 'x'}),
          isFalse,
        );
        expect(
          folding.foldingArgumentsConstraint(<String, Object?>{
            'selectionLines': <Object?>[1, 'x'],
          }),
          isFalse,
        );
      });
    });

    group('RangesLimitReporter', () {
      test('limit reflects foldingMaximumRegions; update fires only on change', () {
        final folding.ICodeEditorForFolding editor =
            _FakeCodeEditor(<String, Object?>{'56': 5000});
        final folding.RangesLimitReporter reporter =
            folding.RangesLimitReporter(editor);
        expect(reporter.limit, 5000);

        int fires = 0;
        final IDisposableSub disposable = IDisposableSub(
            reporter.onDidChange((_) => fires++));
        expect(reporter.computed, 0);
        expect(reporter.limited, false);

        reporter.update(10, false);
        expect(fires, 1);
        expect(reporter.computed, 10);
        reporter.update(10, false); // no change
        expect(fires, 1);
        reporter.update(20, 15);
        expect(fires, 2);
        expect(reporter.computed, 20);
        expect(reporter.limited, 15);
        disposable.dispose();
        reporter.dispose();
      });
    });

    group('static ids / action metadata', () {
      test('context key + contribution id + fold level ids', () {
        expect(folding.CONTEXT_FOLDING_ENABLED.key, 'foldingEnabled');
        expect(folding.FoldingController.ID, 'editor.contrib.folding');
        expect(folding.FoldLevelAction.actionId(3), 'editor.foldLevel3');
      });

      test('all 19 registered actions carry exact source ids', () {
        final List<String> ids = <String>[
          folding.UnfoldAction().id,
          folding.UnFoldRecursivelyAction().id,
          folding.FoldAction().id,
          folding.FoldRecursivelyAction().id,
          folding.ToggleFoldRecursivelyAction().id,
          folding.FoldAllAction().id,
          folding.UnfoldAllAction().id,
          folding.FoldAllBlockCommentsAction().id,
          folding.FoldAllRegionsAction().id,
          folding.UnfoldAllRegionsAction().id,
          folding.FoldAllExceptAction().id,
          folding.UnfoldAllExceptAction().id,
          folding.ToggleFoldAction().id,
          folding.GotoParentFoldAction().id,
          folding.GotoPreviousFoldAction().id,
          folding.GotoNextFoldAction().id,
          folding.FoldRangeFromSelectionAction().id,
          folding.RemoveFoldRangeFromSelectionAction().id,
          folding.ToggleImportFoldAction().id,
        ];
        expect(ids, <String>[
          'editor.unfold',
          'editor.unfoldRecursively',
          'editor.fold',
          'editor.foldRecursively',
          'editor.toggleFoldRecursively',
          'editor.foldAll',
          'editor.unfoldAll',
          'editor.foldAllBlockComments',
          'editor.foldAllMarkerRegions',
          'editor.unfoldAllMarkerRegions',
          'editor.foldAllExcept',
          'editor.unfoldAllExcept',
          'editor.toggleFold',
          'editor.gotoParentFold',
          'editor.gotoPreviousFold',
          'editor.gotoNextFold',
          'editor.createFoldingRangeFromSelection',
          'editor.removeManualFoldingRanges',
          'editor.toggleImportFold',
        ]);
        expect(ids.length, 19);
      });
    });

    group('action.invoke drives FoldingModel', () {
      late fm.FoldingModel foldingModel;

      setUp(() {
        const List<String> lines = <String>[
          '#region',
          '#endregion',
          'class A {',
          '  void foo() {',
          '    if (true) {',
          '        return;',
          '    }',
          '    if (true) {',
          '      return;',
          '    }',
          '  }',
          '}',
        ];
        final _FoldingTextModel textModel = _FoldingTextModel(lines.join('\n'));
        foldingModel =
            fm.FoldingModel(textModel, _FakeDecorationProvider(textModel));
        foldingModel.update(irp.computeRanges(textModel, false, null));
      });

      // A minimal controller double for actions that call
      // triggerFoldingModelChanged(): the method is a no-op on a fresh model
      // with no scheduler, so a controller with null fields is enough.
      // Actions under test never call controller methods; a plain marker
      // object suffices (only RemoveFold/ToggleImport need a real controller).
      Object controllerFor(_FakeCodeEditor editor) => Object();

      test('FoldAction / UnfoldAction toggle collapse at a location', () {
        final _FakeCodeEditor editor = _FakeCodeEditor(<String, Object?>{});
        editor.selections = <sel.Selection>[sel.Selection(3, 1, 3, 1)];
        final Object controller = controllerFor(editor);

        folding.FoldAction().invoke(controller, foldingModel, editor,
            folding.FoldingArguments(levels: 1));
        expect(foldingModel.getRegionAtLine(3)!.isCollapsed, isTrue);

        folding.UnfoldAction().invoke(controller, foldingModel, editor,
            folding.FoldingArguments(levels: 1));
        expect(foldingModel.getRegionAtLine(3)!.isCollapsed, isFalse);
      });

      test('FoldAllAction / UnfoldAllAction collapse / expand everything', () {
        final _FakeCodeEditor editor = _FakeCodeEditor(<String, Object?>{});
        final Object controller = controllerFor(editor);

        folding.FoldAllAction().invoke(controller, foldingModel, editor, null);
        for (int i = 0; i < foldingModel.regions.length; i++) {
          expect(foldingModel.regions.isCollapsed(i), isTrue);
        }
        folding.UnfoldAllAction().invoke(controller, foldingModel, editor, null);
        for (int i = 0; i < foldingModel.regions.length; i++) {
          expect(foldingModel.regions.isCollapsed(i), isFalse);
        }
      });

      test('FoldLevelAction collapses regions at the selected level', () {
        final _FakeCodeEditor editor = _FakeCodeEditor(<String, Object?>{});
        final Object controller = controllerFor(editor);
        final folding.FoldLevelAction action = folding.FoldLevelAction(
          folding.FoldingActionOptions(id: folding.FoldLevelAction.actionId(2),
              label: 'Fold Level 2', precondition: folding.CONTEXT_FOLDING_ENABLED),
        );
        action.invoke(controller, foldingModel, editor, null);
        int collapsed = 0;
        for (int i = 0; i < foldingModel.regions.length; i++) {
          if (foldingModel.regions.isCollapsed(i)) collapsed++;
        }
        expect(collapsed, greaterThan(0));
      });

      test('FoldRangeFromSelectionAction creates a manual range', () {
        final _FakeCodeEditor editor = _FakeCodeEditor(<String, Object?>{});
        editor.selections = <sel.Selection>[sel.Selection(3, 1, 5, 1)];
        final Object controller = controllerFor(editor);
        folding.FoldRangeFromSelectionAction().invoke(
            controller, foldingModel, editor, null);
        bool found = false;
        for (int i = 0; i < foldingModel.regions.length; i++) {
          if (foldingModel.regions.getSource(i) == fr.FoldSource.userDefined) {
            found = true;
          }
        }
        expect(found, isTrue);
      });
    });
  });
}

// ---------------------------------------------------------------------------
// Test doubles
// ---------------------------------------------------------------------------

class IDisposableSub {
  IDisposableSub(this.d);
  final dynamic d;
  void dispose() => (d as dynamic).dispose();
}

class _FakeCodeEditor implements folding.ICodeEditorForFolding {
  _FakeCodeEditor(this.options);
  final Map<String, Object?> options;
  @override
  Object getOptions() {
    // Mirror source defaults for all EditorOptions the controller reads.
    final Map<String, Object?> merged = <String, Object?>{
      '${EditorOption.folding}': true,
      '${EditorOption.foldingStrategy}': 'auto',
      '${EditorOption.unfoldOnClickAfterEndOfLine}': false,
      '${EditorOption.foldingImportsByDefault}': false,
      '${EditorOption.showFoldingControls}': 'mouseover',
      '${EditorOption.foldingHighlight}': true,
      '${EditorOption.foldingMaximumRegions}': 5000,
    };
    merged.addAll(options);
    return merged;
  }
  @override
  Object? getModel() => null;
  @override
  List<sel.Selection>? getSelections() => selections;
  @override
  sel.Selection? getSelection() => selections?.isEmpty == false ? selections!.first : null;
  List<sel.Selection>? selections = <sel.Selection>[];
  @override
  void setSelection(Object s) {}
  @override
  void setSelections(List<sel.Selection> s) => selections = s;
  @override
  void setHiddenAreas(List<dynamic> ranges, Object owner) {}
  @override
  void revealPositionInCenterIfOutsideViewport(dynamic position, int type) {}
  @override
  void Function(Object)? get onDidChangeModel => null;
  @override
  void Function(Object)? get onDidChangeConfiguration => null;
  @override
  void Function(Object)? get onDidChangeModelContent => null;
  @override
  void Function()? get onDidChangeCursorPosition => null;
  @override
  void Function(Object)? get onMouseDown => null;
  @override
  void Function(Object)? get onMouseUp => null;
  @override
  void Function()? get onDidChangeModelLanguageConfiguration => null;
  @override
  Object? getContribution(String id) => null;
}

class _FakeContextKey {
  void set(Object? v) {}
}

class _FakeLangConfigService
    implements folding.LanguageConfigurationServiceForFolding {
  @override
  Object getLanguageConfiguration(String languageId) => <String, Object?>{};
}

class _FakeDebounceService implements folding.DebounceServiceForFolding {
  @override
  Object forService(Object provider, String name, [Map<String, Object?>? options]) =>
      _FakeDebounce();
}

class _FakeDebounce implements folding.FeatureDebounceInfoForFolding {
  @override
  num update(Object model, num elapsed) => 200;
}

class _FakeLanguageFeatures implements folding.LanguageFeaturesForFolding {
  @override
  Object get foldingRangeProvider => <String, Object?>{};
}

class _FoldingTextModel implements irp.ITextModelForIndentRanges, fm.ITextModelForFoldingModel {
  _FoldingTextModel(String text) : _lines = text.split('\n');
  final List<String> _lines;
  @override
  int getLineCount() => _lines.length;
  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];
  @override
  int getLineMaxColumn(int lineNumber) => _lines[lineNumber - 1].length + 1;
  @override
  String getLanguageId() => 'plaintext';
  @override
  irp.ITextModelOptionsForIndentRanges getOptions() => _Opts(4);
  IRange? getDecorationRange(String id) => null;
}

class _Opts implements irp.ITextModelOptionsForIndentRanges {
  _Opts(this.tabSize);
  @override
  final int tabSize;
}

class _FakeDecorationProvider implements fm.IDecorationProvider {
  _FakeDecorationProvider(this.model);
  final _FoldingTextModel model;
  @override
  fm.IModelDecorationOptions getDecorationOption(bool b, bool h, bool m) => _FakeOpt();
  @override
  T? changeDecorations<T>(T? Function(fm.IModelDecorationsChangeAccessor a) cb) => cb(_Acc());
  @override
  void removeDecorations(List<String> ids) {}
}

class _FakeOpt implements fm.IModelDecorationOptions {}
class _Acc implements fm.IModelDecorationsChangeAccessor {
  @override
  void changeDecorationOptions(String id, fm.IModelDecorationOptions options) {}
  @override
  List<String> deltaDecorations(List<String> old, List<fm.IModelDeltaDecoration> n) =>
      List<String>.generate(n.length, (int i) => 'dec$i');
}


class _FakeContextKeyService {
  dynamic createKey<T>(String key, T? defaultValue) => _FakeContextKey();
  dynamic createContextKeyValue(String key) => null;
}
