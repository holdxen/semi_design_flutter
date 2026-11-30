// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestOvertypingCapturer.ts
// (74 lines). Translated 1:1. Do not refactor.
//
// Adaptations: ICodeEditor / SuggestModel are opaque carriers read
// structurally; the overtyped info tuple is a Dart record.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable;

/// 1:1: `{ value: string; multiline: boolean }`.
typedef OvertypedInfo = ({String value, bool multiline});

/// 1:1: `export class OvertypingCapturer implements IDisposable`.
class OvertypingCapturer implements IDisposable {
  OvertypingCapturer(Object editor, Object suggestModel) {
    _disposables.add((editor as dynamic).onWillType((Object _) {
      if (_locked || !(editor as dynamic).hasModel()) {
        return;
      }

      final List<Object> selections =
          (editor as dynamic).getSelections() as List<Object>;
      final int selectionsLength = selections.length;

      // Check if it will overtype any selections
      bool willOvertype = false;
      for (int i = 0; i < selectionsLength; i++) {
        if (!(selections[i] as dynamic).isEmpty()) {
          willOvertype = true;
          break;
        }
      }
      if (!willOvertype) {
        if (_lastOvertyped.isNotEmpty) {
          _lastOvertyped.clear();
        }
        return;
      }

      _lastOvertyped = List<OvertypedInfo?>.filled(selectionsLength, null, growable: true);
      final Object model = (editor as dynamic).getModel() as Object;
      for (int i = 0; i < selectionsLength; i++) {
        final Object selection = selections[i];
        // Check for overtyping capturer restrictions
        if ((model as dynamic).getValueLengthInRange(selection) as int >
            OvertypingCapturer._maxSelectionLength) {
          return;
        }
        _lastOvertyped[i] = (
          value: (model as dynamic).getValueInRange(selection) as String,
          multiline: (selection as dynamic).startLineNumber !=
              (selection as dynamic).endLineNumber,
        );
      }
    }));

    _disposables.add((suggestModel as dynamic).onDidTrigger((Object e) {
      _locked = true;
    }));

    _disposables.add((suggestModel as dynamic).onDidCancel((Object e) {
      _locked = false;
    }));
  }

  static const int _maxSelectionLength = 51200;

  final DisposableStore _disposables = DisposableStore();

  List<OvertypedInfo?> _lastOvertyped = <OvertypedInfo?>[];
  bool _locked = false;

  /// 1:1: `getLastOvertypedInfo(idx)`.
  OvertypedInfo? getLastOvertypedInfo(int idx) {
    if (idx >= 0 && idx < _lastOvertyped.length) {
      return _lastOvertyped[idx];
    }
    return null;
  }

  @override
  void dispose() {
    _disposables.dispose();
  }
}
