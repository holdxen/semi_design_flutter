// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/tree/quickTree.ts @bfbf12b
// (252 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `QuickInput` base comes from the freshly ported
//     `browser/quickInput.dart` (whose DOM lives behind `QuickInputUI`).
//   * `QuickInputUI.tree` is narrowed to [IQuickTreeControllerLike] so the
//     controller calls keep their source shape while the list stack stays
//     unported.
//   * `Event.fromObservable(this._value, this._store)` is `eventFromObservable`
//     over the port's `observableValue`.
//   * `registerVisibleAutorun(fn)` = `autorun(reader => if
//     (this._visible.read(reader)) fn(reader))`, exactly as the source.
//   * `setTimeout0` comes from `base/common/platform.dart`.
//   * `visibilities` literals stay `Map<String, bool?>` (the port's
//     `Visibilities` typedef) with keys in source order.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart'
    show Emitter, Event, eventFromObservable;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/observable.dart'
    show ISettableObservable, IReaderWithStore, autorun, observableValue;
import '../../../../base/common/platform.dart' show setTimeout0;
import '../../common/quick_input.dart'
    show IQuickTreeItem, IQuickTreeItemButtonEvent, QuickInputType;
import '../quick_input.dart' show QuickInput, QuickInputUI, Visibilities;
import './quick_input_tree.dart' show getParentNodeState;

/// Narrowed `ui.tree` surface (`QuickInputTreeController` is unported).
abstract class IQuickTreeControllerLike {
  Event<List<IQuickTreeItem>> get onDidChangeCheckedLeafItems;
  Event<Object> get onDidChangeCheckboxState;
  Event<Object> get onDidTriggerButton;
  Object get tree;
  List<IQuickTreeItem> getActiveItems();
  List<IQuickTreeItem> getCheckedLeafItems();
  void filter(String value);
  void updateFilterOptions(Map<String, Object?> options);
  void checkAll(bool checked);
  void setTreeData(List<IQuickTreeItem> treeData);
  void focus(int focus);
  bool get sortByLabel;
  set sortByLabel(bool value);
}

/// 1:1: `QuickTree<T extends IQuickTreeItem> extends QuickInput`.
class QuickTree<T extends IQuickTreeItem> extends QuickInput {
  QuickTree(QuickInputUI ui) : super(ui);

  /// 1:1: `private static readonly DEFAULT_ARIA_LABEL`.
  static const String DEFAULT_ARIA_LABEL = 'Type to narrow down results.';

  @override
  String get type => QuickInputType.QuickTree;

  final ISettableObservable<String, void> _value =
      observableValue<String, void>('value', '');
  final ISettableObservable<String?, void> _ariaLabel =
      observableValue<String?, void>('ariaLabel', null);
  final ISettableObservable<String?, void> _placeholder =
      observableValue<String?, void>('placeholder', null);
  final ISettableObservable<bool, void> _matchOnDescription =
      observableValue<bool, void>('matchOnDescription', false);
  final ISettableObservable<bool, void> _matchOnLabel =
      observableValue<bool, void>('matchOnLabel', true);
  final ISettableObservable<bool, void> _sortByLabel =
      observableValue<bool, void>('sortByLabel', true);
  final ISettableObservable<List<T>, void> _activeItems =
      observableValue<List<T>, void>('activeItems', <T>[]);
  final ISettableObservable<List<T>, void> _itemTree =
      observableValue<List<T>, void>('itemTree', <T>[]);

  late final Event<String> onDidChangeValue =
      eventFromObservable<String>(_value, disposableStore);

  late final Event<List<T>> onDidChangeActive =
      eventFromObservable<List<T>>(_activeItems, disposableStore);

  late final Emitter<List<T>> _onDidChangeCheckedLeafItems =
      register(Emitter<List<T>>());

  /// 1:1: `readonly onDidChangeCheckedLeafItems`.
  Event<List<T>> get onDidChangeCheckedLeafItems =>
      _onDidChangeCheckedLeafItems.event;

  late final Emitter<T> _onDidChangeCheckboxState = register(Emitter<T>());

  /// 1:1: `readonly onDidChangeCheckboxState`.
  Event<T> get onDidChangeCheckboxState => _onDidChangeCheckboxState.event;

  late final Emitter<void> _onDidAcceptEmitter = register(Emitter<void>());

  /// 1:1: `readonly onDidAccept`.
  late final Event<void> onDidAccept;

  /// 1:1: `constructor(ui)`.
  void initialize() {
    onDidAccept = _anyEvent<void>(ui.onDidAccept, _onDidAcceptEmitter.event);
    _registerAutoruns();
    register(((ui.tree as IQuickTreeControllerLike)
            .onDidChangeCheckedLeafItems)((List<IQuickTreeItem> e) {
      _onDidChangeCheckedLeafItems.fire(e.cast<T>());
    }));
    register((((ui.tree as IQuickTreeControllerLike)
            .onDidChangeCheckboxState)((Object e) {
      _onDidChangeCheckboxState.fire((e as dynamic).item as T);
    })));
    // Sync active items with tree focus changes
    register((((ui.tree as IQuickTreeControllerLike).tree as dynamic)
            .onDidChangeFocus as Event<Object>)((Object e) {
      _activeItems.set(
          ((ui.tree as IQuickTreeControllerLike)
                  .getActiveItems()
                  .cast<T>()),
          null,
          null);
    }));
  }

  /// 1:1: `Event.any(a, b)`.
  static Event<TResult> _anyEvent<TResult>(Event<Object?> a, Event<TResult> b) =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          _JoinedDisposable(
            a(listener, thisArgs, disposables),
            b(listener, thisArgs, disposables),
          );

  String get value => _value.get();
  set value(String value) => _value.set(value, null, null);

  String? get ariaLabel => _ariaLabel.get();
  set ariaLabel(String? ariaLabel) => _ariaLabel.set(ariaLabel, null, null);

  String? get placeholder => _placeholder.get();
  set placeholder(String? placeholder) =>
      _placeholder.set(placeholder, null, null);

  bool get matchOnDescription => _matchOnDescription.get();
  set matchOnDescription(bool matchOnDescription) =>
      _matchOnDescription.set(matchOnDescription, null, null);

  bool get matchOnLabel => _matchOnLabel.get();
  set matchOnLabel(bool matchOnLabel) =>
      _matchOnLabel.set(matchOnLabel, null, null);

  bool get sortByLabel => _sortByLabel.get();
  set sortByLabel(bool sortByLabel) =>
      _sortByLabel.set(sortByLabel, null, null);

  List<T> get activeItems => _activeItems.get();
  set activeItems(List<T> activeItems) =>
      _activeItems.set(activeItems, null, null);

  List<T> get itemTree => _itemTree.get();

  /// 1:1: `get onDidTriggerItemButton()`.
  /// 1:1: `get onDidTriggerItemButton()` — the source cast is `as
  /// Event<IQuickTreeItemButtonEvent<T>>`; the port's controller exposes
  /// `Event<Object>`, so the widening cast is expressed through [Event].
  Event<IQuickTreeItemButtonEvent<T>> get onDidTriggerItemButton {
    final Event<Object> source =
        (ui.tree as IQuickTreeControllerLike).onDidTriggerButton;
    return (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
        source(listener, thisArgs, disposables);
  }

  /// 1:1: `get checkedLeafItems()`.
  List<T> get checkedLeafItems => (ui.tree as IQuickTreeControllerLike)
      .getCheckedLeafItems()
      .cast<T>();

  /// 1:1: `setItemTree(itemTree)`.
  void setItemTree(List<T> itemTree) => _itemTree.set(itemTree, null, null);

  /// 1:1: `getParent(element)`.
  T? getParent(T element) {
    final Object? parent = ((ui.tree as IQuickTreeControllerLike).tree
            as dynamic)
        .getParentElement(element) as Object?;
    return parent as T?;
  }

  /// 1:1: `expand(element)`.
  void expand(T element) =>
      ((ui.tree as IQuickTreeControllerLike).tree as dynamic).expand(element);

  /// 1:1: `collapse(element)`.
  void collapse(T element) => ((ui.tree as IQuickTreeControllerLike).tree
      as dynamic)
      .collapse(element);

  /// 1:1: `isCollapsed(element)`.
  bool isCollapsed(T element) =>
      ((ui.tree as IQuickTreeControllerLike).tree as dynamic)
          .isCollapsed(element) as bool;

  /// 1:1: `focusOnInput()`.
  void focusOnInput() => (ui.inputBox as dynamic).setFocus();

  /// 1:1: `reveal(element)`.
  void reveal(T element) {
    ((ui.tree as IQuickTreeControllerLike).tree as dynamic).reveal(element);
    ((ui.tree as IQuickTreeControllerLike).tree as dynamic)
        .setFocus(<T>[element]);
  }

  @override
  void show() {
    if (!visible) {
      final Visibilities visibilities = <String, bool?>{
        // `!!this.step` — JS truthiness, so 0 counts as absent.
        'title': (title ?? '').isNotEmpty ||
            (step != null && step != 0) ||
            titleButtons.isNotEmpty,
        'description': (description ?? '').isNotEmpty,
        'checkAll': true,
        'checkBox': true,
        'inputBox': true,
        'progressBar': true,
        'visibleCount': true,
        'count': true,
        'ok': true,
        'list': false,
        'tree': true,
        'message': (validationMessage ?? '').isNotEmpty,
        'customButton': false,
      };
      ui.setVisibilities(visibilities);
      visibleDisposables.add((ui.inputBox as dynamic).onDidChange(
          (String value) => _value.set(value, null, null)));
      visibleDisposables.add((((ui.tree as IQuickTreeControllerLike)
              .onDidChangeCheckboxState)((Object e) {
        final Object checkAllState = getParentNodeState(<Object?>[
          ...((ui.tree as IQuickTreeControllerLike).tree as dynamic)
              .getNode()
              .children as List<Object?>,
        ]);
        if ((ui.checkAll as dynamic).checked != checkAllState) {
          (ui.checkAll as dynamic).checked = checkAllState;
        }
      })));
      visibleDisposables.add(((ui.checkAll as dynamic).onChange((Object e) {
        final bool checked = (ui.checkAll as dynamic).checked as bool;
        (ui.tree as IQuickTreeControllerLike).checkAll(checked);
      })));
      visibleDisposables.add((((ui.tree as IQuickTreeControllerLike)
              .onDidChangeCheckedLeafItems)((List<IQuickTreeItem> e) {
        (ui.count as dynamic).setCount(e.length);
      })));
    }
    super.show();

    // Initial state
    // TODO@TylerLeonhardt: Without this setTimeout, the screen reader will not
    // read out the final count of checked items correctly. Investigate a better
    // way to do this. ref https://github.com/microsoft/vscode/issues/258617
    setTimeout0(() => (ui.count as dynamic)
        .setCount((ui.tree as IQuickTreeControllerLike)
            .getCheckedLeafItems()
            .length));
    final Object checkAllState = getParentNodeState(<Object?>[
      ...((ui.tree as IQuickTreeControllerLike).tree as dynamic)
          .getNode()
          .children as List<Object?>,
    ]);
    if ((ui.checkAll as dynamic).checked != checkAllState) {
      (ui.checkAll as dynamic).checked = checkAllState;
    }
  }

  @override
  void update() {
    if (!visible) {
      return;
    }

    final Visibilities visibilities = <String, bool?>{
      // `!!this.step` — JS truthiness, so 0 counts as absent.
      'title': (title ?? '').isNotEmpty ||
          (step != null && step != 0) ||
          titleButtons.isNotEmpty,
      'description': (description ?? '').isNotEmpty,
      'checkAll': true,
      'checkBox': true,
      'inputBox': true,
      'progressBar': true,
      'visibleCount': true,
      'count': true,
      'ok': true,
      'tree': true,
      'message': (validationMessage ?? '').isNotEmpty,
    };
    ui.setVisibilities(visibilities);
    super.update();
  }

  /// 1:1: `_registerListeners()` (empty in the source).
  void registerListeners() {}

  // TODO: Move to using autoruns instead of update function
  /// 1:1: `_registerAutoruns()`.
  void _registerAutoruns() {
    registerVisibleAutorun((IReaderWithStore reader) {
      final String value = _value.read(reader);
      (ui.inputBox as dynamic).value = value;
      (ui.tree as IQuickTreeControllerLike).filter(value);
    });
    registerVisibleAutorun((IReaderWithStore reader) {
      String? ariaLabel = _ariaLabel.read(reader);
      if (ariaLabel == null || ariaLabel.isEmpty) {
        ariaLabel = (placeholder == null || placeholder!.isEmpty)
            ? QuickTree.DEFAULT_ARIA_LABEL
            : placeholder!;
        // If we have a title, include it in the aria label.
        if ((title ?? '').isNotEmpty) {
          ariaLabel += ' - $title';
        }
      }
      if ((ui.list as dynamic).ariaLabel != ariaLabel) {
        (ui.list as dynamic).ariaLabel = ariaLabel;
      }
      if ((ui.inputBox as dynamic).ariaLabel != ariaLabel) {
        (ui.inputBox as dynamic).ariaLabel = ariaLabel;
      }
    });
    registerVisibleAutorun((IReaderWithStore reader) {
      final String? placeholder = _placeholder.read(reader);
      if ((ui.inputBox as dynamic).placeholder != placeholder) {
        (ui.inputBox as dynamic).placeholder = placeholder ?? '';
      }
    });
    registerVisibleAutorun((IReaderWithStore reader) {
      final bool matchOnLabel = _matchOnLabel.read(reader);
      final bool matchOnDescription = _matchOnDescription.read(reader);
      (ui.tree as IQuickTreeControllerLike).updateFilterOptions(
          <String, Object?>{
            'matchOnLabel': matchOnLabel,
            'matchOnDescription': matchOnDescription,
          });
    });
    registerVisibleAutorun((IReaderWithStore reader) {
      final bool sortByLabel = _sortByLabel.read(reader);
      (ui.tree as IQuickTreeControllerLike).sortByLabel = sortByLabel;
    });
    registerVisibleAutorun((IReaderWithStore reader) {
      final List<T> itemTree = _itemTree.read(reader);
      (ui.tree as IQuickTreeControllerLike).setTreeData(itemTree);
    });
  }

  /// 1:1: `registerVisibleAutorun(fn)`.
  void registerVisibleAutorun(void Function(IReaderWithStore reader) fn) {
    register(autorun((IReaderWithStore reader) {
      if (visibleObservable.read(reader)) {
        fn(reader);
      }
    }));
  }

  /// 1:1: `focus(focus)`.
  void focus(int focus) {
    (ui.tree as IQuickTreeControllerLike).focus(focus);
    // To allow things like space to check/uncheck items
    ((ui.tree as IQuickTreeControllerLike).tree as dynamic).domFocus();
  }

  /// Programmatically accepts an item. Used internally for keyboard navigation.
  /// @param inBackground Whether you are accepting an item in the background
  /// and keeping the picker open.
  ///
  /// 1:1: `accept(_inBackground?)`.
  void accept([bool? inBackground]) {
    _onDidAcceptEmitter.fire(null);
  }
}

/// Joins two subscription handles (`Event.any` in the source).
class _JoinedDisposable implements IDisposable {
  _JoinedDisposable(this._a, this._b);

  final Object? _a;
  final Object? _b;

  @override
  void dispose() {
    final Object? a = _a;
    if (a is IDisposable) {
      a.dispose();
    }
    final Object? b = _b;
    if (b is IDisposable) {
      b.dispose();
    }
  }
}
