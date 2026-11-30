import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_decorations.dart'
    as fd;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_model.dart'
    show IModelDecorationsChangeAccessor;

void main() {
  group('foldingDecorations.ts (1:1)', () {
    late fd.FoldingDecorationProvider provider;

    setUp(() => provider = fd.FoldingDecorationProvider(_NoopEditor()));

    test('hidden wins over collapsed/manual', () {
      expect(
        identical(
          provider.getDecorationOption(true, true, true),
          fd.FoldingDecorationProvider.hiddenRangeDecoration,
        ),
        isTrue,
      );
    });

    test('showFoldingControls=never: highlight / non-highlight / expanded', () {
      provider.showFoldingControls = 'never';
      expect(
        identical(
          provider.getDecorationOption(true, false, false),
          fd.FoldingDecorationProvider.noControlsCollapsedHighlightedRangeDecoration,
        ),
        isTrue,
      );
      provider.showFoldingHighlights = false;
      expect(
        identical(
          provider.getDecorationOption(true, false, false),
          fd.FoldingDecorationProvider.noControlsCollapsedRangeDecoration,
        ),
        isTrue,
      );
      expect(
        identical(
          provider.getDecorationOption(false, false, false),
          fd.FoldingDecorationProvider.noControlsExpandedRangeDecoration,
        ),
        isTrue,
      );
    });

    test('collapsed provider vs manual, both highlight variants', () {
      provider.showFoldingControls = 'always';
      expect(
        identical(
          provider.getDecorationOption(true, false, false),
          fd.FoldingDecorationProvider.collapsedHighlightedVisualDecoration,
        ),
        isTrue,
      );
      expect(
        identical(
          provider.getDecorationOption(true, false, true),
          fd.FoldingDecorationProvider.manuallyCollapsedHighlightedVisualDecoration,
        ),
        isTrue,
      );
      provider.showFoldingHighlights = false;
      expect(
        identical(
          provider.getDecorationOption(true, false, false),
          fd.FoldingDecorationProvider.collapsedVisualDecoration,
        ),
        isTrue,
      );
      expect(
        identical(
          provider.getDecorationOption(true, false, true),
          fd.FoldingDecorationProvider.manuallyCollapsedVisualDecoration,
        ),
        isTrue,
      );
    });

    test('expanded mouseover uses auto-hide variants; always uses visible', () {
      // default showFoldingControls = 'mouseover'
      expect(
        identical(
          provider.getDecorationOption(false, false, false),
          fd.FoldingDecorationProvider.expandedAutoHideVisualDecoration,
        ),
        isTrue,
      );
      expect(
        identical(
          provider.getDecorationOption(false, false, true),
          fd.FoldingDecorationProvider.manuallyExpandedAutoHideVisualDecoration,
        ),
        isTrue,
      );
      provider.showFoldingControls = 'always';
      expect(
        identical(
          provider.getDecorationOption(false, false, false),
          fd.FoldingDecorationProvider.expandedVisualDecoration,
        ),
        isTrue,
      );
      expect(
        identical(
          provider.getDecorationOption(false, false, true),
          fd.FoldingDecorationProvider.manuallyExpandedVisualDecoration,
        ),
        isTrue,
      );
    });

    test('12 decoration options carry source field values', () {
      // collapsed visual: AlwaysGrows + inline-folded + whole line + chevron
      final collapsed = fd.FoldingDecorationProvider
          .collapsedVisualDecoration as fd.FoldingDecorationOptions;
      expect(collapsed.description, 'folding-collapsed-visual-decoration');
      expect(collapsed.isWholeLine, isTrue);
      expect(collapsed.afterContentClassName, 'inline-folded');
      expect(collapsed.linesDecorationsTooltip, fd.collapsed);

      // expanded visual: NeverGrows + alwaysShowFoldIcons prefix
      final expanded = fd.FoldingDecorationProvider.expandedVisualDecoration
          as fd.FoldingDecorationOptions;
      expect(expanded.description, 'folding-expanded-visual-decoration');
      expect(
        expanded.firstLineDecorationClassName,
        startsWith('alwaysShowFoldIcons '),
      );
      expect(expanded.linesDecorationsTooltip, fd.expanded);

      // highlighted variants carry folded-background + minimap
      final highlighted = fd.FoldingDecorationProvider
          .collapsedHighlightedVisualDecoration as fd.FoldingDecorationOptions;
      expect(highlighted.className, 'folded-background');
      expect(highlighted.minimap, isNotNull);
      expect(highlighted.minimap!['position'], isNotNull);

      // hidden: NeverGrows, no tooltip
      final hidden = fd.FoldingDecorationProvider.hiddenRangeDecoration
          as fd.FoldingDecorationOptions;
      expect(hidden.description, 'folding-hidden-range-decoration');
      expect(hidden.linesDecorationsTooltip, isNull);

      // manual icons differ from automatic ones
      final auto = fd.FoldingDecorationProvider.expandedAutoHideVisualDecoration
          as fd.FoldingDecorationOptions;
      final manual = fd.FoldingDecorationProvider
          .manuallyExpandedAutoHideVisualDecoration as fd.FoldingDecorationOptions;
      expect(auto.firstLineDecorationClassName,
          isNot(manual.firstLineDecorationClassName));
    });

    test('theme colors and icons registered with source ids', () {
      expect(fd.foldBackground, 'editor.foldBackground');
      expect(fd.foldPlaceholderForeground, 'editor.foldPlaceholderForeground');
      expect(fd.foldingControlForeground, 'editorGutter.foldingControlForeground');
      expect(fd.foldingExpandedIcon.id, 'folding-expanded');
      expect(fd.foldingCollapsedIcon.id, 'folding-collapsed');
      expect(fd.foldingManualCollapsedIcon.id, 'folding-manual-collapsed');
      expect(fd.foldingManualExpandedIcon.id, 'folding-manual-expanded');
    });

    test('changeDecorations / removeDecorations delegate to editor', () {
      final editor = _RecordingEditor();
      final p = fd.FoldingDecorationProvider(editor);
      p.changeDecorations((accessor) => 42);
      expect(editor.changeCalls, 1);
      expect(editor.lastResult, 42);
      p.removeDecorations(<String>['a', 'b']);
      expect(editor.removed, <String>['a', 'b']);
    });
  });
}

class _NoopEditor implements fd.ICodeEditorForFoldingDecorations {
  @override
  T? changeDecorations<T>(T? Function(IModelDecorationsChangeAccessor accessor) callback) => null;
  @override
  void removeDecorations(List<String> decorationIds) {}
}

class _RecordingEditor implements fd.ICodeEditorForFoldingDecorations {
  int changeCalls = 0;
  Object? lastResult;
  List<String> removed = <String>[];

  @override
  T? changeDecorations<T>(T? Function(IModelDecorationsChangeAccessor accessor) callback) {
    changeCalls++;
    final T? result = callback(_FakeAccessor()) as T?;
    lastResult = result;
    return result;
  }

  @override
  void removeDecorations(List<String> decorationIds) => removed = decorationIds;
}


class _FakeAccessor implements IModelDecorationsChangeAccessor {
  @override
  void changeDecorationOptions(String id, dynamic options) {}
  @override
  List<String> deltaDecorations(List<String> oldIds, List<dynamic> newDecorations) => <String>[];
}
