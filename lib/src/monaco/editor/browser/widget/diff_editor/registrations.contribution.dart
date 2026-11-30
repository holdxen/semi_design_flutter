// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/diff_editor/registrations.contribution.ts
// (96 lines). Translated 1:1. Do not refactor.
//
// Adaptations: color/icon registries and ModelDecorationOptions are carriers.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' show localize;

/// 1:1: registered color id.
typedef DiffColorId = String;

DiffColorId _registerColor(String id, Object defaults, String description) => id;

DiffColorId _registerIcon(String id, Object base, String description) => id;

/// 1:1: `IModelDecorationOptions` carrier.
class DiffDecorationOptions {
  DiffDecorationOptions({
    required this.className,
    required this.description,
    this.isWholeLine,
    this.linesDecorationsClassName,
    this.marginClassName,
    this.shouldFillLineOnLineBreak,
  });
  final String className;
  final String description;
  final bool? isWholeLine;
  final String? linesDecorationsClassName;
  final String? marginClassName;
  final bool? shouldFillLineOnLineBreak;
}

DiffDecorationOptions _register(DiffDecorationOptions options) => options;

final String diffMoveBorder = _registerColor(
  'diffEditor.move.border',
  '#8b8b8b9c',
  localize('diffEditor.move.border',
      'The border color for text that got moved in the diff editor.'),
);
final String diffMoveBorderActive = _registerColor(
  'diffEditor.moveActive.border',
  '#FFA500',
  localize('diffEditor.moveActive.border',
      'The active border color for text that got moved in the diff editor.'),
);
final String diffEditorUnchangedRegionShadow = _registerColor(
  'diffEditor.unchangedRegionShadow',
  <String, Object?>{
    'dark': '#000000',
    'light': '#737373BF',
    'hcDark': '#000000',
    'hcLight': '#737373BF',
  },
  localize('diffEditor.unchangedRegionShadow',
      'The color of the shadow around unchanged region widgets.'),
);

final String diffInsertIcon = _registerIcon(
    'diff-insert', 'add',
    localize('diffInsertIcon', 'Line decoration for inserts in the diff editor.'));
final String diffRemoveIcon = _registerIcon(
    'diff-remove', 'remove',
    localize('diffRemoveIcon', 'Line decoration for removals in the diff editor.'));

final DiffDecorationOptions diffLineAddDecorationBackgroundWithIndicator =
    _register(DiffDecorationOptions(
  className: 'line-insert',
  description: 'line-insert',
  isWholeLine: true,
  linesDecorationsClassName: 'insert-sign codicon-$diffInsertIcon',
  marginClassName: 'gutter-insert',
));
final DiffDecorationOptions diffLineDeleteDecorationBackgroundWithIndicator =
    _register(DiffDecorationOptions(
  className: 'line-delete',
  description: 'line-delete',
  isWholeLine: true,
  linesDecorationsClassName: 'delete-sign codicon-$diffRemoveIcon',
  marginClassName: 'gutter-delete',
));
final DiffDecorationOptions diffLineAddDecorationBackground =
    _register(DiffDecorationOptions(
  className: 'line-insert',
  description: 'line-insert',
  isWholeLine: true,
  marginClassName: 'gutter-insert',
));
final DiffDecorationOptions diffLineDeleteDecorationBackground =
    _register(DiffDecorationOptions(
  className: 'line-delete',
  description: 'line-delete',
  isWholeLine: true,
  marginClassName: 'gutter-delete',
));
final DiffDecorationOptions diffAddDecoration = _register(DiffDecorationOptions(
  className: 'char-insert',
  description: 'char-insert',
  shouldFillLineOnLineBreak: true,
));
final DiffDecorationOptions diffWholeLineAddDecoration =
    _register(DiffDecorationOptions(
  className: 'char-insert',
  description: 'char-insert',
  isWholeLine: true,
));
final DiffDecorationOptions diffAddDecorationEmpty =
    _register(DiffDecorationOptions(
  className: 'char-insert diff-range-empty',
  description: 'char-insert diff-range-empty',
));
final DiffDecorationOptions diffDeleteDecoration =
    _register(DiffDecorationOptions(
  className: 'char-delete',
  description: 'char-delete',
  shouldFillLineOnLineBreak: true,
));
final DiffDecorationOptions diffWholeLineDeleteDecoration =
    _register(DiffDecorationOptions(
  className: 'char-delete',
  description: 'char-delete',
  isWholeLine: true,
));
final DiffDecorationOptions diffDeleteDecorationEmpty =
    _register(DiffDecorationOptions(
  className: 'char-delete diff-range-empty',
  description: 'char-delete diff-range-empty',
));
