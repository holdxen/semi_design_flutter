// ---------------------------------------------------------------------------
// Port of
// vscode/src/vs/editor/contrib/goto_symbol/browser/link/goToDefinitionAtPosition.ts
// @bfbf12b (323 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `ICodeEditor` / `ITextModel` / services / link gestures are `dynamic`
//     carriers reached through injectable hooks so the contribution can be
//     exercised without a browser.
//   - TS module-load contribution registration becomes
//     [registerGotoDefinitionAtPosition].
// ---------------------------------------------------------------------------

import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show IRange, Range;

/// 1:1: `MouseTargetType.CONTENT_TEXT` / `CONTENT_WIDGET`.
const int mouseTargetTypeContentText = 1;
const int mouseTargetTypeContentWidget = 2;

/// 1:1: marker for `ModelDecorationInjectedTextOptions`.
class ModelDecorationInjectedTextOptions {}

/// 1:1: `MarkdownString` surface used for hover messages.
class GotoDefinitionMarkdownString {
  GotoDefinitionMarkdownString([this.value = '']);

  String value;

  GotoDefinitionMarkdownString appendText(String text) {
    value += text;
    return this;
  }

  GotoDefinitionMarkdownString appendCodeblock(String languageId, String code) {
    value += '```$languageId\n$code\n```';
    return this;
  }
}

/// 1:1: `ClickLinkGesture` surface.
abstract class GotoDefinitionGesture {
  Object onMouseMoveOrRelevantKeyDown(void Function(Object event) listener);
  Object onExecute(void Function(Object event) listener);
  Object onCancel(void Function() listener);
  void dispose();
}

GotoDefinitionGesture Function(Object editor) gotoDefinitionGestureFactory =
    (Object editor) => throw UnimplementedError();

Future<List<Object?>?> Function(Position position) gotoDefinitionFindDefinitions =
    (Position position) async => null;

Future<Object?> Function(Object uri) gotoDefinitionCreateModelReference =
    (Object uri) async => null;

String? Function(Object uri) gotoDefinitionGuessLanguageId = (Object uri) => null;

bool Function(Object model) gotoDefinitionProviderHas = (Object model) => false;

bool Function() gotoDefinitionValidateState = () => false;

bool Function() gotoDefinitionInPeekEditor = () => false;

void Function(Map<String, Object?> config, Map<String, Object?> desc)
    gotoDefinitionRunAction = (
  Map<String, Object?> config,
  Map<String, Object?> desc,
) {};

/// 1:1: `class GotoDefinitionAtPositionEditorContribution`.
class GotoDefinitionAtPositionEditorContribution {
  static const String ID = 'editor.contrib.gotodefinitionatposition';
  static const int MAX_SOURCE_PREVIEW_LINES = 8;

  GotoDefinitionAtPositionEditorContribution(
    this._editor,
    this._textModelResolverService,
    this._languageService,
    this._languageFeaturesService,
  ) {
    _linkDecorations = (_editor as dynamic).createDecorationsCollection() as GotoDefinitionDecorations;
    _linkGesture = gotoDefinitionGestureFactory(_editor);
    _linkGesture.onMouseMoveOrRelevantKeyDown((Object event) {
      final List<Object?> pair = event as List<Object?>;
      _startFindDefinitionFromMouse(
        pair[0] as Map<String, Object?>,
        pair.length > 1 ? pair[1] as Map<String, Object?>? : null,
      );
    });
    _linkGesture.onExecute((Object event) {
      final Map<String, Object?> mouseEvent = event as Map<String, Object?>;
      if (isEnabled(mouseEvent)) {
        final Object? position = (mouseEvent['target'] as Map<String, Object?>?)?['position'];
        gotoDefinition(position as Position, mouseEvent['hasSideBySideModifier'] == true)
            .then((Object? value) => null, onError: (Object error) => null)
            .whenComplete(removeLinkDecorations);
      }
    });
    _linkGesture.onCancel(() {
      removeLinkDecorations();
      _currentWordAtPosition = null;
    });
  }

  static GotoDefinitionAtPositionEditorContribution? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as GotoDefinitionAtPositionEditorContribution?;

  final Object _editor;
  final Object _textModelResolverService;
  final Object _languageService;
  final Object _languageFeaturesService;

  Object get textModelResolverService => _textModelResolverService;
  Object get languageService => _languageService;
  Object get languageFeaturesService => _languageFeaturesService;

  late final GotoDefinitionDecorations _linkDecorations;
  late final GotoDefinitionGesture _linkGesture;
  Map<String, Object?>? _currentWordAtPosition;
  dynamic _previousPromise;

  GotoDefinitionDecorations get linkDecorations => _linkDecorations;

  /// 1:1: `startFindDefinitionFromCursor(position)`.
  Future<void> startFindDefinitionFromCursor(Position position) async {
    await startFindDefinition(position);
    (_editor as dynamic).onDidChangeCursorPosition((Object e) {
      _currentWordAtPosition = null;
      removeLinkDecorations();
    });
    (_editor as dynamic).onKeyDown((Object e) {
      _currentWordAtPosition = null;
      removeLinkDecorations();
    });
  }

  /// 1:1: `startFindDefinitionFromMouse(mouseEvent, withKey?)`.
  void _startFindDefinitionFromMouse(
    Map<String, Object?> mouseEvent,
    Map<String, Object?>? withKey,
  ) {
    final Map<String, Object?> target =
        (mouseEvent['target'] as Map<String, Object?>?) ?? <String, Object?>{};
    if (target['type'] == mouseTargetTypeContentWidget &&
        _linkDecorations.length > 0) {
      return;
    }
    if ((_editor as dynamic).hasModel() != true || !isEnabled(mouseEvent, withKey)) {
      _currentWordAtPosition = null;
      removeLinkDecorations();
      return;
    }
    startFindDefinition(target['position'] as Position);
  }

  /// 1:1: `startFindDefinition(position)`.
  Future<void> startFindDefinition(Position position) async {
    final Object? model = (_editor as dynamic).getModel();
    final Object? word = model == null ? null : _wordAtPosition(model, position);
    Map<String, Object?>? wordMap;
    if (word is Map) {
      wordMap = word.cast<String, Object?>();
    } else if (word != null) {
      wordMap = <String, Object?>{
        'word': (word as dynamic).word,
        'startColumn': (word as dynamic).startColumn,
        'endColumn': (word as dynamic).endColumn,
      };
    }
    if (wordMap == null) {
      _currentWordAtPosition = null;
      removeLinkDecorations();
      return;
    }
    if (_currentWordAtPosition != null &&
        _currentWordAtPosition!['startColumn'] == wordMap['startColumn'] &&
        _currentWordAtPosition!['endColumn'] == wordMap['endColumn'] &&
        _currentWordAtPosition!['word'] == wordMap['word']) {
      return;
    }
    _currentWordAtPosition = wordMap;

    if (_previousPromise != null) {
      _previousPromise.cancel();
      _previousPromise = null;
    }
    _previousPromise = gotoDefinitionFindDefinitions(position);

    late final List<Object?>? results;
    try {
      results = await (_previousPromise as Future<List<Object?>?>);
    } catch (_) {
      return;
    }
    if (results == null || results.isEmpty || !gotoDefinitionValidateState()) {
      removeLinkDecorations();
      return;
    }

    final Map<String, Object?> first =
        (results.first as Map).cast<String, Object?>();
    Range linkRange;
    if (first['originSelectionRange'] != null) {
      linkRange = _rangeOf(first['originSelectionRange'] as Object)!;
    } else {
      linkRange = Range(
        position.lineNumber,
        wordMap['startColumn'] as int,
        position.lineNumber,
        wordMap['endColumn'] as int,
      );
    }

    if (results.length > 1) {
      Range combinedRange = linkRange;
      for (final Object? result in results) {
        final Object? origin =
            (result as Map).cast<String, Object?>()['originSelectionRange'];
        if (origin != null) {
          combinedRange = combinedRange.plusRange(_rangeOf(origin)!);
        }
      }
      addDecoration(
        combinedRange,
        GotoDefinitionMarkdownString().appendText(
            'Click to show ${results.length} definitions.'),
      );
    } else {
      final Object? uri = first['uri'];
      if (uri == null) return;
      final Object? ref = await gotoDefinitionCreateModelReference(uri);
      if (ref == null) return;
      final Object? refObject = ref is Map ? ref['object'] : (ref as dynamic).object;
      final Object? textEditorModel = refObject is Map
          ? refObject['textEditorModel']
          : refObject == null
              ? null
              : (refObject as dynamic).textEditorModel;
      if (textEditorModel == null) {
        _disposeModelReference(ref);
        return;
      }
      final Map<String, Object?> resultRange =
          (first['range'] as Map).cast<String, Object?>();
      final int startLineNumber = resultRange['startLineNumber'] as int;
      if (startLineNumber < 1 ||
          startLineNumber > (textEditorModel as dynamic).getLineCount()) {
        (ref as dynamic).dispose();
        return;
      }
      final String previewValue =
          getPreviewValue(textEditorModel, startLineNumber, first);
      final String? languageId = gotoDefinitionGuessLanguageId(uri);
      addDecoration(
        linkRange,
        previewValue.isEmpty
            ? null
            : GotoDefinitionMarkdownString()
                .appendCodeblock(languageId ?? '', previewValue),
      );
      _disposeModelReference(ref);
    }
  }

  /// 1:1: `getPreviewValue(textEditorModel, startLineNumber, result)`.
  String getPreviewValue(
    Object textEditorModel,
    int startLineNumber,
    Map<String, Object?> result,
  ) {
    Range rangeToUse = _rangeOf(result['range'] as Object)!;
    final int numberOfLinesInRange =
        rangeToUse.endLineNumber - rangeToUse.startLineNumber;
    if (numberOfLinesInRange >= MAX_SOURCE_PREVIEW_LINES) {
      rangeToUse = getPreviewRangeBasedOnIndentation(
          textEditorModel, startLineNumber);
    }
    rangeToUse = (textEditorModel as dynamic).validateRange(rangeToUse) as Range;
    return stripIndentationFromPreviewRange(
        textEditorModel, startLineNumber, rangeToUse);
  }

  /// 1:1: `stripIndentationFromPreviewRange(...)`.
  String stripIndentationFromPreviewRange(
    Object textEditorModel,
    int startLineNumber,
    IRange previewRange,
  ) {
    final int startIndent =
        (textEditorModel as dynamic).getLineFirstNonWhitespaceColumn(startLineNumber) as int;
    int minIndent = startIndent;
    for (int endLineNumber = startLineNumber + 1;
        endLineNumber < previewRange.endLineNumber;
        endLineNumber++) {
      final int endIndent = (textEditorModel as dynamic)
          .getLineFirstNonWhitespaceColumn(endLineNumber) as int;
      minIndent = minIndent < endIndent ? minIndent : endIndent;
    }
    final String raw =
        (textEditorModel as dynamic).getValueInRange(previewRange) as String;
    return raw
        .replaceAll(RegExp('^\\s{${minIndent - 1}}', multiLine: true), '')
        .trim();
  }

  /// 1:1: `getPreviewRangeBasedOnIndentation(...)`.
  Range getPreviewRangeBasedOnIndentation(
      Object textEditorModel, int startLineNumber) {
    final int startIndent =
        (textEditorModel as dynamic).getLineFirstNonWhitespaceColumn(startLineNumber) as int;
    final int lineCount = (textEditorModel as dynamic).getLineCount() as int;
    final int maxLineNumber = lineCount < startLineNumber + MAX_SOURCE_PREVIEW_LINES
        ? lineCount
        : startLineNumber + MAX_SOURCE_PREVIEW_LINES;
    int endLineNumber = startLineNumber + 1;
    for (; endLineNumber < maxLineNumber; endLineNumber++) {
      final int endIndent = (textEditorModel as dynamic)
          .getLineFirstNonWhitespaceColumn(endLineNumber) as int;
      if (startIndent == endIndent) break;
    }
    return Range(startLineNumber, 1, endLineNumber + 1, 1);
  }

  void addDecoration(Range range, GotoDefinitionMarkdownString? hoverMessage) {
    _linkDecorations.set(<Object?>[
      <String, Object?>{
        'range': range,
        'options': <String, Object?>{
          'description': 'goto-definition-link',
          'inlineClassName': 'goto-definition-link',
          'hoverMessage': hoverMessage,
        },
      },
    ]);
  }

  void removeLinkDecorations() => _linkDecorations.clear();

  /// 1:1: `isEnabled(mouseEvent, withKey?)`.
  bool isEnabled(Map<String, Object?> mouseEvent,
      [Map<String, Object?>? withKey]) {
    if ((_editor as dynamic).hasModel() != true) return false;
    if (mouseEvent['isLeftClick'] != true) return false;
    if (mouseEvent['isNoneOrSingleMouseDown'] != true) return false;
    final Map<String, Object?> target =
        (mouseEvent['target'] as Map<String, Object?>?) ?? <String, Object?>{};
    if (target['type'] != mouseTargetTypeContentText) return false;
    final Map<String, Object?> detail =
        (target['detail'] as Map<String, Object?>?) ?? <String, Object?>{};
    final Object? injectedText = detail['injectedText'];
    if (injectedText != null &&
        (injectedText as Map<String, Object?>)['options']
            is ModelDecorationInjectedTextOptions) {
      return false;
    }
    if (mouseEvent['hasTriggerModifier'] != true &&
        (withKey == null || withKey['keyCodeIsTriggerKey'] != true)) {
      return false;
    }
    final Object? model = (_editor as dynamic).getModel();
    return model != null && gotoDefinitionProviderHas(model);
  }

  Future<Object?> findDefinition(Position position, Object token) async {
    final Object? model = (_editor as dynamic).getModel();
    if (model == null) return null;
    return gotoDefinitionFindDefinitions(position);
  }

  /// 1:1: `gotoDefinition(position, openToSide)`.
  Future<Object?> gotoDefinition(Position position, bool openToSide) async {
    (_editor as dynamic).setPosition(position);
    return (_editor as dynamic).invokeWithinContext((Object accessor) {
      final bool canPeek = !openToSide &&
          (_editor as dynamic).getOption('definitionLinkOpensInPeek') == true &&
          !gotoDefinitionInPeekEditor();
      gotoDefinitionRunAction(
        <String, Object?>{
          'openToSide': openToSide,
          'openInPeek': canPeek,
          'muteMessage': true,
        },
        <String, Object?>{
          'title': <String, Object?>{'value': '', 'original': ''},
          'id': '',
          'precondition': null,
        },
      );
      return null;
    });
  }

  void dispose() {
    _linkGesture.dispose();
  }
}

void _disposeModelReference(Object ref) {
  if (ref is Map) {
    final Object? dispose = ref['dispose'];
    if (dispose is Function) dispose();
  } else {
    (ref as dynamic).dispose();
  }
}

Object? _wordAtPosition(Object model, Position position) {
  if (model is Map) return model;
  return (model as dynamic).getWordAtPosition(position);
}

Range? _rangeOf(Object value) {
  if (value is Range) return value;
  if (value is IRange) {
    return Range(value.startLineNumber, value.startColumn,
        value.endLineNumber, value.endColumn);
  }
  if (value is Map) {
    final Map<dynamic, dynamic> raw = value;
    return Range(
      raw['startLineNumber'] as int,
      raw['startColumn'] as int,
      raw['endLineNumber'] as int,
      raw['endColumn'] as int,
    );
  }
  return null;
}

/// 1:1: `IEditorDecorationsCollection` carrier.
class GotoDefinitionDecorations {
  final List<Object?> _items = <Object?>[];

  int get length => _items.length;
  void set(List<Object?> decorations) {
    _items
      ..clear()
      ..addAll(decorations);
  }

  void clear() => _items.clear();
  List<Object?> get() => List<Object?>.from(_items);
}

final List<List<Object?>> gotoDefinitionRegisteredContributions =
    <List<Object?>>[];

bool _gotoDefinitionRegistered = false;

/// 1:1: module-load `registerEditorContribution`.
void registerGotoDefinitionAtPosition() {
  if (_gotoDefinitionRegistered) return;
  _gotoDefinitionRegistered = true;
  gotoDefinitionRegisteredContributions.add(<Object?>[
    GotoDefinitionAtPositionEditorContribution.ID,
    'GotoDefinitionAtPositionEditorContribution',
    0,
  ]);
}
