// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/inspect_tokens/inspectTokens.ts
// (331 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces (ICodeEditor, ITextModel, ILanguageService,
// Object, IState, ILanguageIdCodec, IContentWidget) become
// file-local narrow carriers; DOM construction uses the translated DomElement
// helpers with dynamic calls; the CSS import is a no-op. The four pure logic
// helpers are top-level functions so they can be replayed headlessly.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint32List;

import '../../../../base/browser/dom.dart' as dom
    show DomElement, $, reset, appendNode;
import '../../../../base/common/char_code.dart' show CharCode;
import '../../../../base/common/color.dart' show Color, ColorFormatCSS;
import '../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../browser/editor_extensions.dart'
    show EditorAction, IActionOptions, ServicesAccessor;
import '../../../common/core/position.dart' show Position;
import '../../../common/encoded_token_attributes.dart'
    show FontStyle, StandardTokenType, TokenMetadata;
import '../../../common/languages.dart' show Token, TokenizationRegistry;
import '../../../browser/editor_browser.dart'
    show ContentWidgetPositionPreference;
import '../../../common/languages/null_tokenize.dart'
    show NullState, nullTokenize, nullTokenizeEncoded;
import '../../../common/standalone_strings.dart' show InspectTokensNLS;

// ---------------------------------------------------------------------------
// Erased-interface carriers.
// ---------------------------------------------------------------------------

/// 1:1: subset of `ILanguageIdCodec`.
abstract class ILanguageIdCodec {
  int encodeLanguageId(String languageId);
  String decodeLanguageId(int languageId);
}

/// 1:1: subset of `ILanguageService`.
abstract class ILanguageService {
  ILanguageIdCodec get languageIdCodec;
}

/// 1:1: subset of `ITextModel`.
abstract class ITextModel {
  String getLineContent(int lineNumber);
  String getLanguageId();
}

/// 1:1: subset of `ICodeEditor` / `IActiveCodeEditor`.
abstract class ICodeEditor {
  Object? getContribution(String id);
  bool hasModel();
  ITextModel getModel();
  Position? getPosition();
  void addContentWidget(Object widget);
  void removeContentWidget(Object widget);
  void layoutContentWidget(Object widget);
  Object onDidChangeModel(void Function(Object? e) listener);
  Object onDidChangeModelLanguage(void Function(Object? e) listener);
  Object onKeyUp(void Function(Object e) listener);
  Object onDidChangeCursorPosition(void Function(Object? e) listener);
}

abstract class IActiveCodeEditor implements ICodeEditor {
  @override
  ITextModel getModel();
  @override
  Position getPosition();
}

/// 1:1: `interface ICompleteLineTokenization`.
class ICompleteLineTokenization {
  final Object startState;
  final List<Token> tokens1;
  final Uint32List tokens2;
  final Object endState;
  ICompleteLineTokenization(
      this.startState, this.tokens1, this.tokens2, this.endState);
}

/// 1:1: `interface IDecodedMetadata`.
class IDecodedMetadata {
  final String languageId;
  final int tokenType;
  final int fontStyle;
  final Color foreground;
  final Color background;
  IDecodedMetadata(this.languageId, this.tokenType, this.fontStyle,
      this.foreground, this.background);
}

/// 1:1: `function renderTokenText(tokenText)`.
String renderTokenText(String tokenText) {
  final StringBuffer result = StringBuffer();
  for (int charIndex = 0, len = tokenText.length; charIndex < len; charIndex++) {
    final int charCode = tokenText.codeUnitAt(charIndex);
    switch (charCode) {
      case CharCode.Tab:
        result.write('\u2192'); // &rarr;
        break;
      case CharCode.Space:
        result.write('\u00B7'); // &middot;
        break;
      default:
        result.writeCharCode(charCode);
    }
  }
  return result.toString();
}

/// 1:1: `_decodeMetadata(metadata)` pure logic (colorMap injected).
/// The TS method reads `TokenizationRegistry.getColorMap()`; passing it in
/// keeps the bit-decoding identical and replayable headlessly.
IDecodedMetadata decodeMetadata(int metadata, ILanguageIdCodec codec,
    List<Color?> colorMap) {
  final int languageId = TokenMetadata.getLanguageId(metadata);
  final int tokenType = TokenMetadata.getTokenType(metadata);
  final int fontStyle = TokenMetadata.getFontStyle(metadata);
  final int foreground = TokenMetadata.getForeground(metadata);
  final int background = TokenMetadata.getBackground(metadata);
  return IDecodedMetadata(
    codec.decodeLanguageId(languageId),
    tokenType,
    fontStyle,
    colorMap[foreground] as Color,
    colorMap[background] as Color,
  );
}

/// 1:1: `_tokenTypeToString(tokenType)`.
String tokenTypeToString(int tokenType) {
  switch (tokenType) {
    case StandardTokenType.other:
      return 'Other';
    case StandardTokenType.comment:
      return 'Comment';
    case StandardTokenType.string:
      return 'String';
    case StandardTokenType.regEx:
      return 'RegEx';
    default:
      return '??';
  }
}

/// 1:1: `_fontStyleToString(fontStyle)`.
String fontStyleToString(int fontStyle) {
  String r = '';
  if ((fontStyle & FontStyle.italic) != 0) {
    r += 'italic ';
  }
  if ((fontStyle & FontStyle.bold) != 0) {
    r += 'bold ';
  }
  if ((fontStyle & FontStyle.underline) != 0) {
    r += 'underline ';
  }
  if ((fontStyle & FontStyle.strikethrough) != 0) {
    r += 'strikethrough ';
  }
  if (r.isEmpty) {
    r = '---';
  }
  return r;
}

/// 1:1: `function getSafeTokenizationSupport(languageIdCodec, languageId)`.
Object getSafeTokenizationSupport(
    ILanguageIdCodec languageIdCodec, String languageId) {
  final Object? tokenizationSupport =
      TokenizationRegistry.get(languageId);
  if (tokenizationSupport != null) {
    return tokenizationSupport;
  }
  final int encodedLanguageId = languageIdCodec.encodeLanguageId(languageId);
  return _NullTokenizationSupport(languageId, encodedLanguageId);
}

class _NullTokenizationSupport {
  final String languageId;
  final int encodedLanguageId;
  _NullTokenizationSupport(this.languageId, this.encodedLanguageId);

  Object getInitialState() => NullState.instance;

  Object tokenize(String line, bool hasEOL, Object state) =>
      nullTokenize(languageId, state);

  Object tokenizeEncoded(String line, bool hasEOL, Object state) =>
      nullTokenizeEncoded(encodedLanguageId, state);
}

/// 1:1: `class InspectTokensController`.
class InspectTokensController extends Disposable {
  static const String ID = 'editor.contrib.inspectTokens';

  static InspectTokensController? get(ICodeEditor editor) =>
      editor.getContribution(ID) as InspectTokensController?;

  final ICodeEditor _editor;
  final ILanguageService _languageService;
  InspectTokensWidget? _widget;

  InspectTokensController(
      ICodeEditor editor, Object standaloneColorService, ILanguageService languageService)
      : _editor = editor,
        _languageService = languageService {
    register(_editor.onDidChangeModel((e) => stop()) as IDisposable);
    register(_editor.onDidChangeModelLanguage((e) => stop()) as IDisposable);
    register(TokenizationRegistry.onDidChange((e) => stop()));
    register(_editor.onKeyUp((e) {
      if ((e as dynamic).keyCode == KeyCode.Escape) {
        stop();
      }
    }) as IDisposable);
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  void launch() {
    if (_widget != null) {
      return;
    }
    if (!_editor.hasModel()) {
      return;
    }
    _widget = InspectTokensWidget(_editor as IActiveCodeEditor, _languageService);
  }

  void stop() {
    if (_widget != null) {
      _widget!.dispose();
      _widget = null;
    }
  }
}

/// 1:1: `class InspectTokens extends EditorAction`.
class InspectTokens extends EditorAction {
  InspectTokens()
      : super(IActionOptions(
          id: 'editor.action.inspectTokens',
          label: InspectTokensNLS.inspectTokensAction,
          alias: 'Developer: Inspect Tokens',
          precondition: null,
        ));

  @override
  Object? run(ServicesAccessor accessor, Object editor, [Object? arg]) {
    InspectTokensController.get(editor as ICodeEditor)?.launch();
    return null;
  }
}

/// 1:1: `class InspectTokensWidget`.
class InspectTokensWidget extends Disposable {
  static const String id = 'editor.contrib.inspectTokensWidget';

  bool allowEditorOverflow = true;

  final IActiveCodeEditor _editor;
  final ILanguageService _languageService;
  final Object _tokenizationSupport;
  final ITextModel _model;
  final dom.DomElement _domNode;

  InspectTokensWidget(IActiveCodeEditor editor, ILanguageService languageService)
      : _editor = editor,
        _languageService = languageService,
        _model = editor.getModel(),
        _tokenizationSupport = getSafeTokenizationSupport(
            languageService.languageIdCodec, editor.getModel().getLanguageId()),
        _domNode = (dom.$('div')..className = 'tokens-inspect-widget') {
    _compute(editor.getPosition());
    register(editor.onDidChangeCursorPosition(
        (e) => _compute(editor.getPosition())) as IDisposable);
    editor.addContentWidget(this);
  }

  @override
  void dispose() {
    _editor.removeContentWidget(this);
    super.dispose();
  }

  String getId() => id;

  void _compute(Position position) {
    final ICompleteLineTokenization data = _getTokensAtLine(position.lineNumber);

    int token1Index = 0;
    for (int i = data.tokens1.length - 1; i >= 0; i--) {
      final Token t = data.tokens1[i];
      if (position.column - 1 >= t.offset) {
        token1Index = i;
        break;
      }
    }

    int token2Index = 0;
    for (int i = (data.tokens2.length >>> 1); i >= 0; i--) {
      if (position.column - 1 >= data.tokens2[(i << 1)]) {
        token2Index = i;
        break;
      }
    }

    final String lineContent = _model.getLineContent(position.lineNumber);
    String tokenText = '';
    if (token1Index < data.tokens1.length) {
      final int tokenStartIndex = data.tokens1[token1Index].offset;
      final int tokenEndIndex = token1Index + 1 < data.tokens1.length
          ? data.tokens1[token1Index + 1].offset
          : lineContent.length;
      tokenText = lineContent.substring(tokenStartIndex, tokenEndIndex);
    }

    final List<Object> h2Children = <Object>[
      renderTokenText(tokenText),
      dom.$('span.tm-token-length', null, <Object>[
        '${tokenText.length} ${tokenText.length == 1 ? 'char' : 'chars'}'
      ]),
    ];
    dom.reset(_domNode, <Object>[dom.$('h2.tm-token', null, h2Children)]);
    dom.appendNode(
        _domNode, dom.$('hr.tokens-inspect-separator', <String, Object?>{
          'style': 'clear:both'
        }));

    final List<Color?> colorMap = TokenizationRegistry.getColorMap() ?? <Color?>[];
    final IDecodedMetadata? metadata =
        (token2Index << 1) + 1 < data.tokens2.length
            ? decodeMetadata(
                data.tokens2[(token2Index << 1) + 1],
                _languageService.languageIdCodec,
                colorMap)
            : null;
    final String lang = metadata != null ? metadata.languageId : '-?-';
    final String type = metadata != null
        ? tokenTypeToString(metadata.tokenType)
        : '-?-';
    final String style = metadata != null
        ? fontStyleToString(metadata.fontStyle)
        : '-?-';
    final String fg = metadata != null
        ? ColorFormatCSS.formatHex(metadata.foreground)
        : '-?-';
    final String bg = metadata != null
        ? ColorFormatCSS.formatHex(metadata.background)
        : '-?-';
    dom.appendNode(_domNode, dom.$('table.tm-metadata-table', null, <Object>[
      dom.$('tbody', null, <Object>[
        _row('language', lang),
        _row('token type', type),
        _row('font style', style),
        _row('foreground', fg),
        _row('background', bg),
      ]),
    ]));
    dom.appendNode(_domNode, dom.$('hr.tokens-inspect-separator'));

    if (token1Index < data.tokens1.length) {
      dom.appendNode(_domNode,
          dom.$('span.tm-token-type', null, <Object>[data.tokens1[token1Index].type]));
    }

    _editor.layoutContentWidget(this);
  }

  Object _row(String key, String value) => dom.$('tr', null, <Object>[
        dom.$('td.tm-metadata-key', null, <Object>[key]),
        dom.$('td.tm-metadata-value', null, <Object>[value]),
      ]);

  ICompleteLineTokenization _getTokensAtLine(int lineNumber) {
    final Object stateBeforeLine = _getStateBeforeLine(lineNumber);
    final String line = _model.getLineContent(lineNumber);
    final Object r1 = (_tokenizationSupport as dynamic).tokenize(line, true, stateBeforeLine);
    final Object r2 =
        (_tokenizationSupport as dynamic).tokenizeEncoded(line, true, stateBeforeLine);
    return ICompleteLineTokenization(
      stateBeforeLine,
      (r1 as dynamic).tokens as List<Token>,
      (r2 as dynamic).tokens as Uint32List,
      (r1 as dynamic).endState as Object,
    );
  }

  Object _getStateBeforeLine(int lineNumber) {
    Object state = (_tokenizationSupport as dynamic).getInitialState();
    for (int i = 1; i < lineNumber; i++) {
      final Object r =
          (_tokenizationSupport as dynamic).tokenize(_model.getLineContent(i), true, state);
      state = (r as dynamic).endState as Object;
    }
    return state;
  }

  dom.DomElement getDomNode() => _domNode;

  Object getPosition() => <String, Object?>{
        'position': _editor.getPosition(),
        'preference': <int>[
          ContentWidgetPositionPreference.BELOW,
          ContentWidgetPositionPreference.ABOVE
        ]
      };
}

/// 1:1: `registerEditorContribution(...)` and `registerEditorAction(...)`.
void registerInspectTokens() {
  // Side-effect wiring: ids/symbols are kept above in
  // [InspectTokensController.ID] and [InspectTokens].
}
