// Port of vscode/src/vs/editor/contrib/inline_completions/browser/view/inline_edits/inlineEditsNewUsers.ts @bfbf12b (173 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ModelPerInlineEdit`, `InlineEditsGutterIndicator` and
//     `InlineEditsCollapsedView` are opaque dynamic carriers supplied by the
//     host; the two latter are not ported yet.
//   - `IStorageService` / `IConfigurationService` are injected dynamic
//     carriers (the TS parameter decorators are service identifiers only).
//   - `timeout` is an injectable hook so the animation loop can be replayed
//     headlessly; the default delegates to the real ported helper.
//   - TS `reader.store.add(...)` becomes the `store` argument of the 1:1
//     `autorunWithStore` helper already present in the observable port.
//   - TS private members stay public where truth replay needs to observe them.
// ---------------------------------------------------------------------------

import '../../../../../../base/common/async.dart' show timeout;
import '../../../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, MutableDisposable;
import '../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        ISettableObservable,
        autorunWithStore,
        derived,
        observableValue,
        runOnChange,
        runOnChangeWithCancellationToken;
import '../../../../../../platform/storage/common/storage.dart'
    show StorageScope, StorageTarget;

/// 1:1: `enum UserKind` (a TS string enum, hence exact string values).
class UserKind {
  static const String firstTime = 'firstTime';
  static const String secondTime = 'secondTime';
  static const String active = 'active';

  const UserKind._();
}

/// 1:1: `timeout(ms)` seam (default: the real ported helper).
typedef InlineEditsNewUsersTimeout = Future<void> Function(int millis);

Future<void> _defaultTimeout(int millis) => timeout(millis) as Future<void>;

/// 1:1: `export class InlineEditsOnboardingExperience extends Disposable`.
class InlineEditsOnboardingExperience extends Disposable {
  InlineEditsOnboardingExperience(
    this._model,
    this._indicator,
    this._collapsedView,
    this._storageService,
    this._configService, {
    this.timeoutFn = _defaultTimeout,
  }) : super() {
    _disposables = MutableDisposable<IDisposable>();
    _setupDone =
        observableValue<Object?, Object?>('setupDone', false);
    _activeCompletionId = derived<Object?, Object?>((IReader reader) {
      final dynamic model = _model.read(reader);
      if (model == null) {
        return null;
      }

      if (_setupDone.read(reader) != true) {
        return null;
      }

      final dynamic indicator = _indicator.read(reader);
      if (indicator == null || indicator.isVisible.read(reader) != true) {
        return null;
      }

      return model.inlineEdit.inlineCompletion.identity.id as Object?;
    });

    register(_initializeDebugSetting());

    // Setup the onboarding experience for new users
    _disposables.value = setupNewUserExperience();

    _setupDone.set(true, null, null);
  }

  final IObservable<Object?> _model;
  final IObservable<Object?> _indicator;
  final dynamic _collapsedView;
  final dynamic _storageService;
  final dynamic _configService;

  /// 1:1: injected `timeout` hook.
  final InlineEditsNewUsersTimeout timeoutFn;

  late final MutableDisposable<IDisposable> _disposables;
  late final ISettableObservable<Object?, Object?> _setupDone;
  late final IObservable<Object?> _activeCompletionId;

  /// Truth-replay accessors for the two ported observables.
  ISettableObservable<Object?, Object?> get setupDone => _setupDone;
  IObservable<Object?> get activeCompletionId => _activeCompletionId;

  /// 1:1: `private setupNewUserExperience(): IDisposable | undefined`.
  IDisposable? setupNewUserExperience() {
    if (getNewUserType() == UserKind.active) {
      return null;
    }

    final DisposableStore disposableStore = DisposableStore();

    bool userHasHoveredOverIcon = false;
    bool inlineEditHasBeenAccepted = false;
    int firstTimeUserAnimationCount = 0;
    int secondTimeUserAnimationCount = 0;

    // pulse animation for new users
    disposableStore.add(runOnChangeWithCancellationToken<Object?, Object?>(
      _activeCompletionId,
      (Object? id, Object? previousValue, List<Object?> deltas,
          CancellationToken token) async {
        if (id == null) {
          return;
        }
        String userType = getNewUserType();

        // User Kind Transition
        switch (userType) {
          case UserKind.firstTime:
            if (firstTimeUserAnimationCount++ >= 5 || userHasHoveredOverIcon) {
              userType = UserKind.secondTime;
              setNewUserType(userType);
            }
            break;
          case UserKind.secondTime:
            if (secondTimeUserAnimationCount++ >= 3 &&
                inlineEditHasBeenAccepted) {
              userType = UserKind.active;
              setNewUserType(userType);
            }
            break;
        }

        // Animation
        switch (userType) {
          case UserKind.firstTime:
            for (int i = 0; i < 3 && !token.isCancellationRequested; i++) {
              final dynamic indicator = _indicator.get();
              await indicator?.triggerAnimation();
              await timeoutFn(500);
            }
            break;
          case UserKind.secondTime:
            final dynamic indicator = _indicator.get();
            indicator?.triggerAnimation();
            break;
        }
      },
    ));

    disposableStore.add(autorunWithStore((IReader reader, DisposableStore store) {
      if ((_collapsedView.isVisible as IObservable<Object?>).read(reader) == true) {
        if (getNewUserType() != UserKind.active) {
          _collapsedView.triggerAnimation();
        }
      }
    }));

    // Remember when the user has hovered over the icon
    disposableStore.add(autorunWithStore((IReader reader, DisposableStore store) {
      final dynamic indicator = _indicator.read(reader);
      if (indicator == null) {
        return;
      }
      store.add(runOnChange<Object?, Object?>(
        indicator.isHoveredOverIcon as IObservable<Object?>,
        (Object? isHovered, Object? previousValue, List<Object?> deltas) {
          if (isHovered == true) {
            userHasHoveredOverIcon = true;
          }
        },
      ));
    }));

    // Remember when the user has accepted an inline edit
    disposableStore.add(autorunWithStore((IReader reader, DisposableStore store) {
      final dynamic model = _model.read(reader);
      if (model == null) {
        return;
      }
      store.add(model.onDidAccept(() {
        inlineEditHasBeenAccepted = true;
      }) as IDisposable);
    }));

    return disposableStore;
  }

  /// 1:1: `private getNewUserType(): UserKind`.
  String getNewUserType() => _storageService.get(
        'inlineEditsGutterIndicatorUserKind',
        StorageScope.APPLICATION,
        UserKind.firstTime,
      ) as String;

  /// 1:1: `private setNewUserType(value: UserKind): void`.
  void setNewUserType(String value) {
    switch (value) {
      case UserKind.firstTime:
        throw BugIndicatingError('UserKind should not be set to first time');
      case UserKind.secondTime:
        break;
      case UserKind.active:
        _disposables.clear();
        break;
    }

    _storageService.store(
      'inlineEditsGutterIndicatorUserKind',
      value,
      StorageScope.APPLICATION,
      StorageTarget.USER,
    );
  }

  /// 1:1: `private _initializeDebugSetting(): IDisposable`.
  IDisposable _initializeDebugSetting() {
    // Debug setting to reset the new user experience
    const String hiddenDebugSetting =
        'editor.inlineSuggest.edits.resetNewUserExperience';
    if (_configService.getValue(hiddenDebugSetting) == true) {
      _storageService.remove(
        'inlineEditsGutterIndicatorUserKind',
        StorageScope.APPLICATION,
      );
    }

    final IDisposable disposable = _configService.onDidChangeConfiguration(
      (dynamic e) {
        if (e.affectsConfiguration(hiddenDebugSetting) == true &&
            _configService.getValue(hiddenDebugSetting) == true) {
          _storageService.remove(
            'inlineEditsGutterIndicatorUserKind',
            StorageScope.APPLICATION,
          );
          _disposables.value = setupNewUserExperience();
        }
      },
    ) as IDisposable;

    return disposable;
  }
}
