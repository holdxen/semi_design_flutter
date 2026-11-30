// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/goto_error/browser/gotoError.ts
// @bfbf12b (491 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - Erased `ServicesAccessor` / `ICodeEditor` / `IMarkerController` are
//     `dynamic`; the marker controller is resolved through
//     [gotoErrorGetController] so browser side effects stay injectable.
//   - TS module-load registrations become [registerGotoErrorContributions].
// ---------------------------------------------------------------------------

/// 1:1: `MarkerController.ID`.
const String markerControllerId = 'editor.contrib.markerController';

/// 1:1: `MarkerController.get(editor)`.
dynamic Function(Object editor) gotoErrorGetController = (Object editor) =>
    (editor as dynamic).getContribution(markerControllerId);

/// 1:1: `registerEditorAction` seam.
void Function(Type action) gotoErrorRegisterAction = (Type action) {};

/// 1:1: `registerEditorContribution` seam.
void Function(String id, Type contribution, int instantiation)
    gotoErrorRegisterContribution = (String id, Type contribution, int instantiation) {};

/// 1:1: `class MarkerNavigationAction extends EditorAction`.
abstract class MarkerNavigationAction {
  MarkerNavigationAction(this._next, this._multiFile, this.desc);

  final bool _next;
  final bool _multiFile;

  /// 1:1: the `IActionOptions` passed to `super(opts)`.
  final Map<String, Object?> desc;

  bool get next => _next;
  bool get multiFile => _multiFile;

  /// 1:1: `async run(_accessor, editor)`.
  Future<void> run(Object accessor, Object editor) async {
    if ((editor as dynamic).hasModel() == true) {
      await (gotoErrorGetController(editor) as dynamic)
          ?.navigate(_next, _multiFile);
    }
  }
}

/// 1:1: `export class NextMarkerAction`.
class NextMarkerAction extends MarkerNavigationAction {
  static const String ID = 'editor.action.marker.next';
  static const String LABEL = 'Go to Next Problem (Error, Warning, Info)';

  NextMarkerAction()
      : super(true, false, <String, Object?>{
          'id': ID,
          'label': LABEL,
          'precondition': null,
          'kbOpts': <String, Object?>{
            'kbExpr': 'focus',
            'primary': 512 | 61,
            'weight': 45,
          },
          'menuOpts': <String, Object?>{
            'menuId': 'title',
            'title': LABEL,
            'icon': 'marker-navigation-next:Icon for goto next marker.',
            'group': 'navigation',
            'order': 1,
          },
        });
}

/// 1:1: `export class PrevMarkerAction`.
class PrevMarkerAction extends MarkerNavigationAction {
  static const String ID = 'editor.action.marker.prev';
  static const String LABEL = 'Go to Previous Problem (Error, Warning, Info)';

  PrevMarkerAction()
      : super(false, false, <String, Object?>{
          'id': ID,
          'label': LABEL,
          'precondition': null,
          'kbOpts': <String, Object?>{
            'kbExpr': 'focus',
            'primary': 1024 | 512 | 61,
            'weight': 45,
          },
          'menuOpts': <String, Object?>{
            'menuId': 'title',
            'title': LABEL,
            'icon': 'marker-navigation-previous:Icon for goto previous marker.',
            'group': 'navigation',
            'order': 2,
          },
        });
}

/// 1:1: `export class NextMarkerInFilesAction`.
class NextMarkerInFilesAction extends MarkerNavigationAction {
  static const String ID = 'editor.action.marker.nextInFiles';

  NextMarkerInFilesAction()
      : super(true, true, <String, Object?>{
          'id': ID,
          'label': 'Go to Next Problem in Files (Error, Warning, Info)',
          'precondition': null,
          'kbOpts': <String, Object?>{
            'kbExpr': 'focus',
            'primary': 61,
            'weight': 45,
          },
          'menuOpts': <String, Object?>{
            'menuId': 'go',
            'title': 'Next Problem',
            'group': '6_problem_nav',
            'order': 1,
          },
        });
}

/// 1:1: `export class PrevMarkerInFilesAction`.
class PrevMarkerInFilesAction extends MarkerNavigationAction {
  static const String ID = 'editor.action.marker.prevInFiles';

  PrevMarkerInFilesAction()
      : super(false, true, <String, Object?>{
          'id': ID,
          'label': 'Go to Previous Problem in Files (Error, Warning, Info)',
          'precondition': null,
          'kbOpts': <String, Object?>{
            'kbExpr': 'focus',
            'primary': 1024 | 61,
            'weight': 45,
          },
          'menuOpts': <String, Object?>{
            'menuId': 'go',
            'title': 'Previous Problem',
            'group': '6_problem_nav',
            'order': 2,
          },
        });
}

/// 1:1: module-load `registerEditorContribution` / `registerEditorAction`s.
void registerGotoErrorContributions() {
  gotoErrorRegisterContribution(markerControllerId, MarkerController, 0);
  gotoErrorRegisterAction(NextMarkerAction);
  gotoErrorRegisterAction(PrevMarkerAction);
  gotoErrorRegisterAction(NextMarkerInFilesAction);
  gotoErrorRegisterAction(PrevMarkerInFilesAction);
}

/// 1:1: `class MarkerController` surface used by the contribution seam.
abstract class MarkerController {
  static const String ID = markerControllerId;
  Future<void> navigate(bool next, bool multiFile);
}
