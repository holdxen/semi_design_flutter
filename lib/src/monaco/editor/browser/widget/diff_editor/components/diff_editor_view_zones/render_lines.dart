// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/components/diff_editor_view_zones/renderLines.ts
//
// File-local carriers reproduce trusted types, font info, StringBuilder,
// LineDecoration, view line renderer, view line data, Position, DOM nodes and
// editor option/model boundaries; replay configurators let the harness drive
// those boundaries and read the rendered HTML, render inputs, option copies
// and model position lookups.

// ---------------------------------------------------------------------------
// trusted types / dom / font info carriers
// ---------------------------------------------------------------------------

class _TrustedTypesPolicy {
  const _TrustedTypesPolicy();

  String createHTML(String value) {
    _replayState.trustedCalls.add(value);
    return value;
  }
}

_TrustedTypesPolicy? createTrustedTypesPolicy(String name, Object options) {
  _replayState.policyCreates.add(name);
  if (!_replayState.trustedPolicy) return null;
  return const _TrustedTypesPolicy();
}

Set<String> _classesFrom(Map<String, dynamic>? spec) {
  final Set<String> out = <String>{};
  final Object? classes = spec?['classes'];
  if (classes is List) {
    for (final Object? name in classes) {
      if (name is String) out.add(name);
    }
  }
  return out;
}

class DomElement {
  DomElement(this.label, [Map<String, dynamic>? spec, this.parentElement])
      : _classes = _classesFrom(spec);

  final String label;
  DomElement? parentElement;
  late final Set<String> _classes;
  final List<DomElement> children = <DomElement>[];
  String _innerHTML = '';

  bool classListContains(String name) => _classes.contains(name);

  String get innerHTML => _innerHTML;

  set innerHTML(String value) {
    _innerHTML = value;
    _replayState.innerHTMLWrites.add(value);
  }

  List<DomElement> querySelectorAll(String selector) {
    final String cls = selector.startsWith('.') ? selector.substring(1) : selector;
    final List<DomElement> out = <DomElement>[];
    void visit(DomElement node) {
      for (final DomElement child in node.children) {
        if (child._classes.contains(cls)) out.add(child);
        visit(child);
      }
    }

    visit(this);
    return out;
  }
}

class FontInfo {
  const FontInfo(
    this.label,
    this.isMonospace,
    this.canUseHalfwidthRightwardsArrow,
    this.typicalHalfwidthCharacterWidth,
    this.spaceWidth,
    this.middotWidth,
    this.wsmiddotWidth,
  );

  final String label;
  final bool isMonospace;
  final bool canUseHalfwidthRightwardsArrow;
  final int typicalHalfwidthCharacterWidth;
  final int spaceWidth;
  final int middotWidth;
  final int wsmiddotWidth;

  factory FontInfo.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> merged = <String, dynamic>{
      'label': 'fontA',
      'isMonospace': true,
      'canUseHalfwidthRightwardsArrow': true,
      'typicalHalfwidthCharacterWidth': 7,
      'spaceWidth': 4,
      'middotWidth': 5,
      'wsmiddotWidth': 3,
      ...json,
    };
    return FontInfo(
      merged['label'] as String,
      merged['isMonospace'] == true,
      merged['canUseHalfwidthRightwardsArrow'] == true,
      _int(merged['typicalHalfwidthCharacterWidth']),
      _int(merged['spaceWidth']),
      _int(merged['middotWidth']),
      _int(merged['wsmiddotWidth']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'label': label,
        'isMonospace': isMonospace,
        'canUseHalfwidthRightwardsArrow': canUseHalfwidthRightwardsArrow,
        'typicalHalfwidthCharacterWidth': typicalHalfwidthCharacterWidth,
        'spaceWidth': spaceWidth,
        'middotWidth': middotWidth,
        'wsmiddotWidth': wsmiddotWidth,
      };
}

void applyFontInfo(DomElement domNode, FontInfo fontInfo) {
  _replayState.fontWrites.add(<Object?>[domNode.label, fontInfo.toJson()]);
}

// ---------------------------------------------------------------------------
// string / token / decoration carriers
// ---------------------------------------------------------------------------

class StringBuilder {
  StringBuilder(this.capacity);

  final int capacity;
  final List<String> pieces = <String>[];

  void appendString(String value) => pieces.add(value);

  String build() {
    _replayState.sbPieces.add(List<String>.from(pieces));
    return pieces.join();
  }
}

class LineTokens {
  const LineTokens(this.label, this.content);

  final String label;
  final String content;

  String getLineContent() => content;

  LineTokens sliceAndInflate(int start, int end, int delta) {
    _replayState.sliceCalls
        .add(<Object?>[label, start, end, delta]);
    return LineTokens(
      '$label.slice($start,$end,$delta)',
      'slice:$start:$end:$delta',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'label': label,
        'content': content,
      };
}

class ModelLineProjectionData {
  const ModelLineProjectionData(this.breakOffsets);

  final List<int> breakOffsets;

  Map<String, Object?> toJson() => <String, Object?>{
        'breakOffsets': List<Object?>.from(breakOffsets),
      };
}

class _Range {
  const _Range(
    this.startLineNumber,
    this.endLineNumber,
    this.startColumn,
    this.endColumn,
  );

  final int startLineNumber;
  final int endLineNumber;
  final int startColumn;
  final int endColumn;

  bool isEmpty() => startLineNumber == endLineNumber && startColumn == endColumn;
}

class InlineDecoration {
  const InlineDecoration(
    this.startLineNumber,
    this.endLineNumber,
    this.startColumn,
    this.endColumn,
    this.inlineClassName,
    this.type,
  );

  final int startLineNumber;
  final int endLineNumber;
  final int startColumn;
  final int endColumn;
  final String inlineClassName;
  final int type;

  _Range get range => _Range(
        startLineNumber,
        endLineNumber,
        startColumn,
        endColumn,
      );

  factory InlineDecoration.fromJson(Map<String, dynamic> json) =>
      InlineDecoration(
        _int(json['startLineNumber']),
        _int(json['endLineNumber']),
        _int(json['startColumn']),
        _int(json['endColumn']),
        json['inlineClassName'] as String? ?? '',
        _int(json['type']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'startLineNumber': startLineNumber,
        'endLineNumber': endLineNumber,
        'startColumn': startColumn,
        'endColumn': endColumn,
        'inlineClassName': inlineClassName,
        'type': type,
      };
}

class LineDecoration {
  const LineDecoration(this.startColumn, this.endColumn, this.className, this.type);

  final int startColumn;
  final int endColumn;
  final String className;
  final int type;

  static List<LineDecoration> filter(
    List<InlineDecoration> decorations,
    int lineNumber,
    int minColumn,
    int maxColumn,
  ) {
    _replayState.filterCalls.add(<String, Object?>{
      'decorations': decorations.map((InlineDecoration d) => d.toJson()).toList(),
      'lineNumber': lineNumber,
      'minColumn': minColumn,
      'maxColumn': maxColumn,
    });
    return decorations
        .where((InlineDecoration d) =>
            d.range.startLineNumber <= lineNumber &&
            d.range.endLineNumber >= lineNumber)
        .map((InlineDecoration d) => LineDecoration(
              d.range.startLineNumber,
              d.range.endLineNumber,
              d.inlineClassName,
              d.type,
            ))
        .toList();
  }

  static List<LineDecoration> extractWrapped(
    List<LineDecoration> decorations,
    int startOffset,
    int endOffset,
  ) {
    _replayState.extractCalls.add(<String, Object?>{
      'decorations': decorations.map((LineDecoration d) => d.toJson()).toList(),
      'startOffset': startOffset,
      'endOffset': endOffset,
    });
    return decorations
        .map((LineDecoration d) => LineDecoration(
              d.startColumn,
              d.endColumn,
              'wrapped:${d.className}',
              d.type,
            ))
        .toList();
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'startColumn': startColumn,
        'endColumn': endColumn,
        'className': className,
        'type': type,
      };
}

// ---------------------------------------------------------------------------
// view line renderer / view line data / position carriers
// ---------------------------------------------------------------------------

class CharacterMapping {
  CharacterMapping(this.length, int partCount) {
    for (int column = 1; column <= length; column++) {
      _horizontalOffsets.add(column * _replayState.charWidth);
    }
  }

  final int length;
  final List<int> _horizontalOffsets = <int>[];

  int getHorizontalOffset(int column) {
    _replayState.mappingQueries.add(<Object?>[length, column]);
    if (column <= 0) return 0;
    return _horizontalOffsets[column - 1];
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'length': length,
        'horizontalOffsets': List<Object?>.from(_horizontalOffsets),
      };
}

class RenderLineOutput {
  const RenderLineOutput(this.characterMapping, this.containsForeignElements);

  final CharacterMapping characterMapping;
  final int containsForeignElements;

  Map<String, Object?> toJson() => <String, Object?>{
        'characterMapping': characterMapping.toJson(),
        'containsForeignElements': containsForeignElements,
      };
}

class RenderLineInput {
  const RenderLineInput(
    this.useMonospaceOptimizations,
    this.canUseHalfwidthRightwardsArrow,
    this.lineContent,
    this.continuesWithWrappedLine,
    this.isBasicASCII,
    this.containsRTL,
    this.fauxIndentLength,
    this.lineTokens,
    this.lineDecorations,
    this.tabSize,
    this.startVisibleColumn,
    this.spaceWidth,
    this.middotWidth,
    this.wsmiddotWidth,
    this.stopRenderingLineAfter,
    this.renderWhitespace,
    this.renderControlCharacters,
    this.fontLigatures,
    this.selectionsOnLine,
    this.textDirection,
    this.verticalScrollbarSize,
    this.renderNewLineWhenEmpty,
    this.useTwoCellFullwidthCharacters,
  );

  final bool useMonospaceOptimizations;
  final bool canUseHalfwidthRightwardsArrow;
  final String lineContent;
  final bool continuesWithWrappedLine;
  final bool isBasicASCII;
  final bool containsRTL;
  final int fauxIndentLength;
  final LineTokens lineTokens;
  final List<LineDecoration> lineDecorations;
  final int tabSize;
  final int startVisibleColumn;
  final int spaceWidth;
  final int middotWidth;
  final int wsmiddotWidth;
  final int stopRenderingLineAfter;
  final String renderWhitespace;
  final bool renderControlCharacters;
  final bool fontLigatures;
  final Object? selectionsOnLine;
  final Object? textDirection;
  final int verticalScrollbarSize;
  final bool renderNewLineWhenEmpty;
  final bool useTwoCellFullwidthCharacters;

  Map<String, Object?> toJson() => <String, Object?>{
        'useMonospaceOptimizations': useMonospaceOptimizations,
        'canUseHalfwidthRightwardsArrow': canUseHalfwidthRightwardsArrow,
        'lineContent': lineContent,
        'continuesWithWrappedLine': continuesWithWrappedLine,
        'isBasicASCII': isBasicASCII,
        'containsRTL': containsRTL,
        'fauxIndentLength': fauxIndentLength,
        'lineTokens': lineTokens.toJson(),
        'lineDecorations': lineDecorations.map((LineDecoration d) => d.toJson()).toList(),
        'tabSize': tabSize,
        'startVisibleColumn': startVisibleColumn,
        'spaceWidth': spaceWidth,
        'middotWidth': middotWidth,
        'wsmiddotWidth': wsmiddotWidth,
        'stopRenderingLineAfter': stopRenderingLineAfter,
        'renderWhitespace': renderWhitespace,
        'renderControlCharacters': renderControlCharacters,
        'fontLigatures': fontLigatures,
        'selectionsOnLine': selectionsOnLine,
        'textDirection': textDirection,
        'verticalScrollbarSize': verticalScrollbarSize,
        'renderNewLineWhenEmpty': renderNewLineWhenEmpty,
        'useTwoCellFullwidthCharacters': useTwoCellFullwidthCharacters,
      };
}

RenderLineOutput renderViewLine(RenderLineInput input, StringBuilder sb) {
  _replayState.renderInputs.add(input.toJson());
  sb.appendString('<render:${input.lineContent}>');
  return RenderLineOutput(
    CharacterMapping(input.lineContent.length, 1),
    _replayState.foreign,
  );
}

class ViewLineRenderingData {
  const ViewLineRenderingData();

  static bool isBasicASCII(String text, bool mightContainNonBasicASCII) {
    if (_replayState.ascii != null) return _replayState.ascii!;
    return text.codeUnits.every((int unit) => unit <= 0x7F);
  }

  static bool containsRTL(
    String text,
    bool isBasicASCII,
    bool mightContainRTL,
  ) {
    if (_replayState.rtl != null) return _replayState.rtl!;
    return !isBasicASCII &&
        text.codeUnits.any((int unit) => unit >= 0x0590 && unit <= 0x08FF);
  }
}

class Position {
  const Position(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  Map<String, Object?> toJson() => <String, Object?>{
        'lineNumber': lineNumber,
        'column': column,
      };
}

int getColumnOfNodeOffset(
  CharacterMapping characterMapping,
  DomElement domNode,
  int offset,
) {
  _replayState.getColumnCalls
      .add(<Object?>[domNode.label, offset, characterMapping.length]);
  return _replayState.columnResult ?? offset + 1;
}

// ---------------------------------------------------------------------------
// editor option / model carriers
// ---------------------------------------------------------------------------

class EditorOption {
  static const String fontInfo = 'fontInfo';
  static const String layoutInfo = 'layoutInfo';
  static const String disableMonospaceOptimizations = 'disableMonospaceOptimizations';
  static const String scrollBeyondLastColumn = 'scrollBeyondLastColumn';
  static const String lineHeight = 'lineHeight';
  static const String stopRenderingLineAfter = 'stopRenderingLineAfter';
  static const String renderWhitespace = 'renderWhitespace';
  static const String renderControlCharacters = 'renderControlCharacters';
  static const String fontLigatures = 'fontLigatures';
  static const String scrollbar = 'scrollbar';
  static const String effectiveFullwidthCharacterWidth = 'effectiveFullwidthCharacterWidth';
}

class EditorFontLigatures {
  static const String OFF = '"liga" off, "calt" off';
}

class _LayoutInfo {
  const _LayoutInfo(this.decorationsWidth, this.effectiveFullwidthCharacterWidth);

  final int decorationsWidth;
  final String effectiveFullwidthCharacterWidth;
}

class IEditorOptions {
  const IEditorOptions();

  Object? get(String option) {
    final Map<String, dynamic> options = _replayState.editorOptions;
    if (option == EditorOption.fontInfo) {
      return FontInfo.fromJson(_asMap(options[EditorOption.fontInfo]));
    }
    if (option == EditorOption.layoutInfo) {
      return _LayoutInfo(
        _int(options['decorationsWidth']),
        options['effectiveFullwidthCharacterWidth'] as String? ?? 'oneCell',
      );
    }
    return options[option];
  }
}

class ITextModel {
  const ITextModel(this.tabSize);

  final int? tabSize;

  IModelOptions getOptions() => IModelOptions(tabSize);
}

class IModelOptions {
  const IModelOptions(this.tabSize);

  final int? tabSize;
}

class ICodeEditor {
  const ICodeEditor();

  IEditorOptions getOptions() => const IEditorOptions();

  ITextModel? getModel() {
    final Object? tabSize = _replayState.editorSpec['tabSize'];
    if (tabSize == null) return null;
    return ITextModel(_int(tabSize));
  }
}

// ---------------------------------------------------------------------------
// ported classes
// ---------------------------------------------------------------------------

_TrustedTypesPolicy? get ttPolicy => _replayState.policy;

RenderLinesResult renderLines(
  LineSource source,
  RenderOptions options,
  List<InlineDecoration> decorations,
  DomElement domNode, [
  bool noExtra = false,
]) {
  applyFontInfo(domNode, options.fontInfo);

  final bool hasCharChanges = decorations.isNotEmpty;

  final StringBuilder sb = StringBuilder(10000);
  int maxCharsPerLine = 0;
  int renderedLineCount = 0;
  final List<int> viewLineCounts = <int>[];
  final List<RenderLineOutputWithOffset> renderOutputs =
      <RenderLineOutputWithOffset>[];
  for (int lineIndex = 0; lineIndex < source.lineTokens.length; lineIndex++) {
    final int lineNumber = lineIndex + 1;
    final LineTokens lineTokens = source.lineTokens[lineIndex];
    final ModelLineProjectionData? lineBreakData =
        source.lineBreakData[lineIndex];
    final List<LineDecoration> actualDecorations = LineDecoration.filter(
      decorations,
      lineNumber,
      1,
      9007199254740991,
    );

    if (lineBreakData != null) {
      int lastBreakOffset = 0;
      for (final int breakOffset in lineBreakData.breakOffsets) {
        final LineTokens viewLineTokens =
            lineTokens.sliceAndInflate(lastBreakOffset, breakOffset, 0);
        final _RenderedLine result = renderOriginalLine(
          renderedLineCount,
          viewLineTokens,
          LineDecoration.extractWrapped(
            actualDecorations,
            lastBreakOffset,
            breakOffset,
          ),
          hasCharChanges,
          source.mightContainNonBasicASCII,
          source.mightContainRTL,
          options,
          sb,
          noExtra,
        );
        maxCharsPerLine =
            maxCharsPerLine > result.maxCharWidth ? maxCharsPerLine : result.maxCharWidth;
        renderOutputs.add(RenderLineOutputWithOffset(
          result.output.characterMapping,
          result.output.containsForeignElements,
          lastBreakOffset,
        ));
        renderedLineCount++;
        lastBreakOffset = breakOffset;
      }
      viewLineCounts.add(lineBreakData.breakOffsets.length);
    } else {
      viewLineCounts.add(1);
      final _RenderedLine result = renderOriginalLine(
        renderedLineCount,
        lineTokens,
        actualDecorations,
        hasCharChanges,
        source.mightContainNonBasicASCII,
        source.mightContainRTL,
        options,
        sb,
        noExtra,
      );
      maxCharsPerLine =
          maxCharsPerLine > result.maxCharWidth ? maxCharsPerLine : result.maxCharWidth;
      renderOutputs.add(RenderLineOutputWithOffset(
        result.output.characterMapping,
        result.output.containsForeignElements,
        0,
      ));
      renderedLineCount++;
    }
  }
  maxCharsPerLine += options.scrollBeyondLastColumn;

  final String html = sb.build();
  final _TrustedTypesPolicy? policy = ttPolicy;
  final String trustedhtml = policy != null ? policy.createHTML(html) : html;
  domNode.innerHTML = trustedhtml;
  final int minWidthInPx = maxCharsPerLine * options.typicalHalfwidthCharacterWidth;

  return RenderLinesResult(
    renderedLineCount,
    minWidthInPx,
    viewLineCounts,
    renderOutputs,
    source,
  );
}

class LineSource {
  LineSource(
    this.lineTokens, [
    List<ModelLineProjectionData?>? lineBreakData,
    this.mightContainNonBasicASCII = true,
    this.mightContainRTL = true,
  ]) : lineBreakData =
            lineBreakData ?? lineTokens.map((LineTokens t) => null).toList();

  final List<LineTokens> lineTokens;
  final List<ModelLineProjectionData?> lineBreakData;
  final bool mightContainNonBasicASCII;
  final bool mightContainRTL;

  Map<String, Object?> toJson() => <String, Object?>{
        'lineTokens': lineTokens.map((LineTokens t) => t.toJson()).toList(),
        'lineBreakData': lineBreakData
            .map((ModelLineProjectionData? b) => b?.toJson())
            .toList(),
        'mightContainNonBasicASCII': mightContainNonBasicASCII,
        'mightContainRTL': mightContainRTL,
      };
}

class RenderOptions {
  const RenderOptions(
    this.tabSize,
    this.fontInfo,
    this.disableMonospaceOptimizations,
    this.typicalHalfwidthCharacterWidth,
    this.scrollBeyondLastColumn,
    this.lineHeight,
    this.lineDecorationsWidth,
    this.stopRenderingLineAfter,
    this.renderWhitespace,
    this.renderControlCharacters,
    this.fontLigatures,
    this.verticalScrollbarSize, [
    this.useTwoCellFullwidthCharacters = false,
    this.setWidth = true,
  ]);

  final int tabSize;
  final FontInfo fontInfo;
  final bool disableMonospaceOptimizations;
  final int typicalHalfwidthCharacterWidth;
  final int scrollBeyondLastColumn;
  final int lineHeight;
  final int lineDecorationsWidth;
  final int stopRenderingLineAfter;
  final String renderWhitespace;
  final bool renderControlCharacters;
  final String fontLigatures;
  final int verticalScrollbarSize;
  final bool useTwoCellFullwidthCharacters;
  final bool setWidth;

  static RenderOptions fromEditor(ICodeEditor editor) {
    final IEditorOptions modifiedEditorOptions = editor.getOptions();
    final FontInfo fontInfo =
        modifiedEditorOptions.get(EditorOption.fontInfo)! as FontInfo;
    final _LayoutInfo layoutInfo =
        modifiedEditorOptions.get(EditorOption.layoutInfo)! as _LayoutInfo;
    final Map<String, dynamic> scrollbar =
        (modifiedEditorOptions.get(EditorOption.scrollbar) as Map).cast<String, dynamic>();

    return RenderOptions(
      editor.getModel()?.getOptions().tabSize ?? 0,
      fontInfo,
      modifiedEditorOptions.get(EditorOption.disableMonospaceOptimizations) == true,
      fontInfo.typicalHalfwidthCharacterWidth,
      _int(modifiedEditorOptions.get(EditorOption.scrollBeyondLastColumn)),
      _int(modifiedEditorOptions.get(EditorOption.lineHeight)),
      layoutInfo.decorationsWidth,
      _int(modifiedEditorOptions.get(EditorOption.stopRenderingLineAfter)),
      modifiedEditorOptions.get(EditorOption.renderWhitespace) as String,
      modifiedEditorOptions.get(EditorOption.renderControlCharacters) == true,
      modifiedEditorOptions.get(EditorOption.fontLigatures) as String,
      _int(scrollbar['verticalScrollbarSize']),
      modifiedEditorOptions.get(EditorOption.effectiveFullwidthCharacterWidth) ==
          'twoCells',
    );
  }

  RenderOptions withSetWidth(bool setWidth) => RenderOptions(
        tabSize,
        fontInfo,
        disableMonospaceOptimizations,
        typicalHalfwidthCharacterWidth,
        scrollBeyondLastColumn,
        lineHeight,
        lineDecorationsWidth,
        stopRenderingLineAfter,
        renderWhitespace,
        renderControlCharacters,
        fontLigatures,
        verticalScrollbarSize,
        useTwoCellFullwidthCharacters,
        setWidth,
      );

  RenderOptions withScrollBeyondLastColumn(int scrollBeyondLastColumn) =>
      RenderOptions(
        tabSize,
        fontInfo,
        disableMonospaceOptimizations,
        typicalHalfwidthCharacterWidth,
        scrollBeyondLastColumn,
        lineHeight,
        lineDecorationsWidth,
        stopRenderingLineAfter,
        renderWhitespace,
        renderControlCharacters,
        fontLigatures,
        verticalScrollbarSize,
        useTwoCellFullwidthCharacters,
        setWidth,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'tabSize': tabSize,
        'fontInfo': fontInfo.toJson(),
        'disableMonospaceOptimizations': disableMonospaceOptimizations,
        'typicalHalfwidthCharacterWidth': typicalHalfwidthCharacterWidth,
        'scrollBeyondLastColumn': scrollBeyondLastColumn,
        'lineHeight': lineHeight,
        'lineDecorationsWidth': lineDecorationsWidth,
        'stopRenderingLineAfter': stopRenderingLineAfter,
        'renderWhitespace': renderWhitespace,
        'renderControlCharacters': renderControlCharacters,
        'fontLigatures': fontLigatures,
        'verticalScrollbarSize': verticalScrollbarSize,
        'useTwoCellFullwidthCharacters': useTwoCellFullwidthCharacters,
        'setWidth': setWidth,
      };
}

class RenderLinesResult {
  const RenderLinesResult(
    this.heightInLines,
    this.minWidthInPx,
    this.viewLineCounts,
    this._renderOutputs,
    this._source,
  );

  final int heightInLines;
  final int minWidthInPx;
  final List<int> viewLineCounts;
  final List<RenderLineOutputWithOffset?> _renderOutputs;
  final LineSource _source;

  Position? getModelPositionAt(DomElement domNode, int offset) {
    DomElement? viewLineElement = domNode;
    while (viewLineElement != null &&
        !viewLineElement.classListContains('view-line')) {
      viewLineElement = viewLineElement.parentElement;
    }

    if (viewLineElement == null) return null;

    final DomElement? container = viewLineElement.parentElement;
    if (container == null) return null;

    final List<DomElement> viewLines = container.querySelectorAll('.view-line');
    int viewLineIndex = -1;
    for (int i = 0; i < viewLines.length; i++) {
      if (viewLines[i] == viewLineElement) {
        viewLineIndex = i;
        break;
      }
    }

    if (viewLineIndex == -1 || viewLineIndex >= _renderOutputs.length) {
      return null;
    }

    int modelLineNumber = 1;
    int remainingViewLines = viewLineIndex;
    for (int i = 0; i < viewLineCounts.length; i++) {
      if (remainingViewLines < viewLineCounts[i]) {
        modelLineNumber = i + 1;
        break;
      }
      remainingViewLines -= viewLineCounts[i];
    }

    if (modelLineNumber > _source.lineTokens.length) return null;

    final RenderLineOutputWithOffset? renderOutput =
        _renderOutputs[viewLineIndex];
    if (renderOutput == null) return null;

    final int column = getColumnOfNodeOffset(
          renderOutput.characterMapping,
          domNode,
          offset,
        ) +
        renderOutput.offset;

    return Position(modelLineNumber, column);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'heightInLines': heightInLines,
        'minWidthInPx': minWidthInPx,
        'viewLineCounts': List<Object?>.from(viewLineCounts),
        'renderOutputs': _renderOutputs
            .map((RenderLineOutputWithOffset? o) => o?.toJson())
            .toList(),
        'source': _source.toJson(),
      };
}

class RenderLineOutputWithOffset extends RenderLineOutput {
  const RenderLineOutputWithOffset(
    CharacterMapping characterMapping,
    int containsForeignElements,
    this.offset,
  ) : super(characterMapping, containsForeignElements);

  final int offset;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'characterMapping': characterMapping.toJson(),
        'containsForeignElements': containsForeignElements,
        'offset': offset,
      };
}

class _RenderedLine {
  const _RenderedLine(this.output, this.maxCharWidth);

  final RenderLineOutput output;
  final int maxCharWidth;
}

_RenderedLine renderOriginalLine(
  int viewLineIdx,
  LineTokens lineTokens,
  List<LineDecoration> decorations,
  bool hasCharChanges,
  bool mightContainNonBasicASCII,
  bool mightContainRTL,
  RenderOptions options,
  StringBuilder sb,
  bool noExtra,
) {
  sb.appendString('<div class="view-line');
  if (!noExtra && !hasCharChanges) {
    sb.appendString(' char-delete');
  }
  sb.appendString('" style="top:');
  sb.appendString('${viewLineIdx * options.lineHeight}');
  if (options.setWidth) {
    sb.appendString('px;width:1000000px;">');
  } else {
    sb.appendString('px;">');
  }

  final String lineContent = lineTokens.getLineContent();
  final bool isBasicASCII =
      ViewLineRenderingData.isBasicASCII(lineContent, mightContainNonBasicASCII);
  final bool containsRTL = ViewLineRenderingData.containsRTL(
    lineContent,
    isBasicASCII,
    mightContainRTL,
  );
  final RenderLineOutput output = renderViewLine(
    RenderLineInput(
      options.fontInfo.isMonospace && !options.disableMonospaceOptimizations,
      options.fontInfo.canUseHalfwidthRightwardsArrow,
      lineContent,
      false,
      isBasicASCII,
      containsRTL,
      0,
      lineTokens,
      decorations,
      options.tabSize,
      0,
      options.fontInfo.spaceWidth,
      options.fontInfo.middotWidth,
      options.fontInfo.wsmiddotWidth,
      options.stopRenderingLineAfter,
      options.renderWhitespace,
      options.renderControlCharacters,
      options.fontLigatures != EditorFontLigatures.OFF,
      null,
      null,
      options.verticalScrollbarSize,
      false,
      options.useTwoCellFullwidthCharacters,
    ),
    sb,
  );

  sb.appendString('</div>');

  final int maxCharWidth =
      output.characterMapping.getHorizontalOffset(output.characterMapping.length);
  return _RenderedLine(output, maxCharWidth);
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

int _int(Object? value, [int fallback = 0]) =>
    value == null ? fallback : (value as num).toInt();

const Map<String, dynamic> _baseFont = <String, dynamic>{
  'label': 'fontA',
  'isMonospace': true,
  'canUseHalfwidthRightwardsArrow': true,
  'typicalHalfwidthCharacterWidth': 7,
  'spaceWidth': 4,
  'middotWidth': 5,
  'wsmiddotWidth': 3,
};

const Map<String, dynamic> _baseOptions = <String, dynamic>{
  'tabSize': 4,
  'disableMonospaceOptimizations': false,
  'typicalHalfwidthCharacterWidth': 7,
  'scrollBeyondLastColumn': 2,
  'lineHeight': 18,
  'lineDecorationsWidth': 12,
  'stopRenderingLineAfter': -1,
  'renderWhitespace': 'selection',
  'renderControlCharacters': true,
  'fontLigatures': 'liga',
  'verticalScrollbarSize': 10,
  'useTwoCellFullwidthCharacters': false,
  'setWidth': true,
  'fontInfo': _baseFont,
};

const Map<String, dynamic> _baseEditorOptions = <String, dynamic>{
  'fontInfo': 'fontInfo',
  'layoutInfo': 'layoutInfo',
  'disableMonospaceOptimizations': false,
  'scrollBeyondLastColumn': 3,
  'lineHeight': 20,
  'stopRenderingLineAfter': 200,
  'renderWhitespace': 'boundary',
  'renderControlCharacters': false,
  'fontLigatures': '"liga" off, "calt" off',
  'scrollbar': <String, dynamic>{'verticalScrollbarSize': 11},
  'effectiveFullwidthCharacterWidth': 'twoCells',
  'decorationsWidth': 15,
};

const Map<String, dynamic> _baseEditor = <String, dynamic>{
  'tabSize': 4,
  'options': _baseEditorOptions,
};

const Map<String, dynamic> _baseSource = <String, dynamic>{
  'lineTokens': <Object?>[
    <String, dynamic>{'label': 't1', 'content': 'abc'},
    <String, dynamic>{'label': 't2', 'content': 'hello'},
  ],
  'lineBreakData': null,
  'mightContainNonBasicASCII': true,
  'mightContainRTL': true,
};

const List<Map<String, dynamic>> _baseDomTree = <Map<String, dynamic>>[
  <String, dynamic>{'label': 'span', 'classes': <String>['tok'], 'parent': 'line1'},
  <String, dynamic>{'label': 'line1', 'classes': <String>['view-line'], 'parent': 'container'},
  <String, dynamic>{'label': 'container', 'classes': <String>[], 'parent': null},
];

class _ReplayState {
  bool trustedPolicy = true;
  int charWidth = 2;
  int foreign = 0;
  bool? ascii;
  bool? rtl;
  int? columnResult;
  Map<String, dynamic> options = Map<String, dynamic>.from(_baseOptions);
  Map<String, dynamic> editorSpec = Map<String, dynamic>.from(_baseEditor);
  Map<String, dynamic> editorOptions = Map<String, dynamic>.from(_baseEditorOptions);
  Map<String, dynamic> source = Map<String, dynamic>.from(_baseSource);
  List<Map<String, dynamic>> decorations = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> domTree = _baseDomTree;

  final List<Object?> fontWrites = <Object?>[];
  final List<Object?> innerHTMLWrites = <Object?>[];
  final List<Object?> policyCreates = <Object?>[];
  final List<Object?> trustedCalls = <Object?>[];
  final List<Object?> sbPieces = <Object?>[];
  final List<Object?> filterCalls = <Object?>[];
  final List<Object?> extractCalls = <Object?>[];
  final List<Object?> sliceCalls = <Object?>[];
  final List<Object?> renderInputs = <Object?>[];
  final List<Object?> mappingQueries = <Object?>[];
  final List<Object?> getColumnCalls = <Object?>[];
  final List<Object?> results = <Object?>[];
  final List<Object?> optionsJson = <Object?>[];
  final List<Object?> positions = <Object?>[];

  RenderLinesResult? lastResult;
  RenderOptions? lastOptions;
  _TrustedTypesPolicy? policy;
}

_ReplayState _replayState = _ReplayState();

void _resetStep(_ReplayState state) {
  state.fontWrites.clear();
  state.innerHTMLWrites.clear();
  state.policyCreates.clear();
  state.trustedCalls.clear();
  state.sbPieces.clear();
  state.filterCalls.clear();
  state.extractCalls.clear();
  state.sliceCalls.clear();
  state.renderInputs.clear();
  state.mappingQueries.clear();
  state.getColumnCalls.clear();
  state.results.clear();
  state.optionsJson.clear();
  state.positions.clear();
}

Map<String, Object?> _snapshot(_ReplayState state, String label) {
  final Map<String, Object?> current = <String, Object?>{
    'label': label,
    'fontWrites': List<Object?>.from(state.fontWrites),
    'innerHTML': List<Object?>.from(state.innerHTMLWrites),
    'policyCreates': List<Object?>.from(state.policyCreates),
    'trustedCalls': List<Object?>.from(state.trustedCalls),
    'sbPieces': List<Object?>.from(state.sbPieces),
    'filterCalls': List<Object?>.from(state.filterCalls),
    'extractCalls': List<Object?>.from(state.extractCalls),
    'sliceCalls': List<Object?>.from(state.sliceCalls),
    'renderInputs': List<Object?>.from(state.renderInputs),
    'mappingQueries': List<Object?>.from(state.mappingQueries),
    'getColumnCalls': List<Object?>.from(state.getColumnCalls),
    'results': List<Object?>.from(state.results),
    'options': List<Object?>.from(state.optionsJson),
    'positions': List<Object?>.from(state.positions),
  };
  _resetStep(state);
  return current;
}

Map<String, dynamic> _asMap(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : <String, dynamic>{};

List<Object?> _asList(Object? value) =>
    value is List ? value.cast<Object?>() : <Object?>[];

RenderOptions _makeOptions(Map<String, dynamic> spec) {
  final Map<String, dynamic> merged = <String, dynamic>{..._baseOptions, ...spec};
  return RenderOptions(
    _int(merged['tabSize']),
    FontInfo.fromJson(_asMap(merged['fontInfo'])),
    merged['disableMonospaceOptimizations'] == true,
    _int(merged['typicalHalfwidthCharacterWidth']),
    _int(merged['scrollBeyondLastColumn']),
    _int(merged['lineHeight']),
    _int(merged['lineDecorationsWidth']),
    _int(merged['stopRenderingLineAfter']),
    merged['renderWhitespace'] as String? ?? 'none',
    merged['renderControlCharacters'] == true,
    merged['fontLigatures'] as String? ?? '',
    _int(merged['verticalScrollbarSize']),
    merged['useTwoCellFullwidthCharacters'] == true,
    merged['setWidth'] != false,
  );
}

LineSource _makeSource(Map<String, dynamic> spec) {
  final List<LineTokens> tokens = _asList(spec['lineTokens']).map((Object? item) {
    final Map<String, dynamic> map = _asMap(item);
    return LineTokens(map['label'] as String? ?? '', map['content'] as String? ?? '');
  }).toList();
  if (spec['useDefaults'] == true) return LineSource(tokens);
  final Object? rawBreaks = spec['lineBreakData'];
  if (rawBreaks == null) return LineSource(tokens);
  final List<ModelLineProjectionData?> breaks = _asList(rawBreaks).map((Object? item) {
    if (item == null) return null;
    return ModelLineProjectionData(
      _asList(_asMap(item)['breakOffsets'])
          .map((Object? offset) => _int(offset))
          .toList(),
    );
  }).toList();
  return LineSource(
    tokens,
    breaks,
    spec['mightContainNonBasicASCII'] != false,
    spec['mightContainRTL'] != false,
  );
}

Map<String, DomElement> _buildDom(List<Map<String, dynamic>> tree) {
  final Map<String, DomElement> byLabel = <String, DomElement>{};
  for (final Map<String, dynamic> spec in tree) {
    byLabel[spec['label'] as String] = DomElement(spec['label'] as String, spec);
  }
  for (final Map<String, dynamic> spec in tree) {
    final DomElement node = byLabel[spec['label'] as String]!;
    final Object? parentLabel = spec['parent'];
    if (parentLabel == null) continue;
    final DomElement? parent = byLabel[parentLabel as String];
    if (parent == null) continue;
    node.parentElement = parent;
    if (spec['unlisted'] != true) parent.children.add(node);
  }
  return byLabel;
}

void _applyStep(
  Map<String, dynamic> step,
  _ReplayState state,
  Map<String, DomElement> nodes,
) {
  if (step.containsKey('setTrustedPolicy')) {
    state.trustedPolicy = step['setTrustedPolicy'] == true;
  }
  if (step.containsKey('setCharWidth')) {
    state.charWidth = _int(step['setCharWidth']);
  }
  if (step.containsKey('setForeign')) state.foreign = _int(step['setForeign']);
  if (step.containsKey('setAscii')) state.ascii = step['setAscii'] as bool?;
  if (step.containsKey('setRtl')) state.rtl = step['setRtl'] as bool?;
  if (step.containsKey('setColumnResult') && step['setColumnResult'] != null) {
    state.columnResult = _int(step['setColumnResult']);
  }
  if (step.containsKey('setOptions')) {
    state.options = <String, dynamic>{...state.options, ..._asMap(step['setOptions'])};
  }
  if (step.containsKey('setEditor')) {
    final Map<String, dynamic> update = _asMap(step['setEditor']);
    state.editorSpec = <String, dynamic>{...state.editorSpec, ...update};
    state.editorOptions = <String, dynamic>{
      ..._baseEditorOptions,
      ..._asMap(update['options']),
    };
  }
  if (step.containsKey('setSource')) state.source = _asMap(step['setSource']);
  if (step.containsKey('setDecorations')) {
    state.decorations = _asList(step['setDecorations'])
        .map((Object? item) => _asMap(item))
        .toList();
  }
  if (step.containsKey('setDomTree')) {
    state.domTree = _asList(step['setDomTree'])
        .map((Object? item) => _asMap(item))
        .toList();
    nodes.clear();
    nodes.addAll(_buildDom(state.domTree));
  }
  if (step.containsKey('render')) {
    final Map<String, dynamic> spec = _asMap(step['render']);
    final RenderOptions options = _makeOptions(<String, dynamic>{
      ...state.options,
      ..._asMap(spec['options']),
    });
    final Object? rawSource = spec['source'];
    final LineSource source = _makeSource(
      rawSource == null || _asMap(rawSource).isEmpty ? state.source : _asMap(rawSource),
    );
    final Object? rawDecorations = spec['decorations'];
    final List<InlineDecoration> decorations = _asList(
      rawDecorations == null || _asList(rawDecorations).isEmpty
          ? state.decorations
          : rawDecorations,
    ).map((Object? item) => InlineDecoration.fromJson(_asMap(item))).toList();
    final DomElement domNode =
        nodes[spec['domNode'] as String? ?? 'dom'] ??
        DomElement('dom');
    final RenderLinesResult result = renderLines(
      source,
      options,
      decorations,
      domNode,
      spec['noExtra'] == true,
    );
    state.results.add(result.toJson());
    state.lastResult = result;
  }
  if (step.containsKey('fromEditor')) {
    const ICodeEditor editor = ICodeEditor();
    final RenderOptions options = RenderOptions.fromEditor(editor);
    state.optionsJson.add(options.toJson());
    state.lastOptions = options;
  }
  if (step.containsKey('wither')) {
    final Map<String, dynamic> spec = _asMap(step['wither']);
    final RenderOptions base = state.lastOptions ?? _makeOptions(state.options);
    final RenderOptions options = spec['kind'] == 'setWidth'
        ? base.withSetWidth(spec['value'] == true)
        : base.withScrollBeyondLastColumn(_int(spec['value']));
    state.optionsJson.add(options.toJson());
    state.lastOptions = options;
  }
  if (step.containsKey('position')) {
    final Map<String, dynamic> spec = _asMap(step['position']);
    if (spec['setColumnResult'] != null) {
      state.columnResult = _int(spec['setColumnResult']);
    }
    RenderLinesResult result = state.lastResult!;
    if (spec['result'] != null) {
      final Map<String, dynamic> r = _asMap(spec['result']);
      final LineSource source = _makeSource(
        r['source'] == null ? state.source : _asMap(r['source']),
      );
      final List<RenderLineOutputWithOffset?> outputs = _asList(r['renderOutputs'])
          .map((Object? item) {
        if (item == null) return null;
        final Map<String, dynamic> o = _asMap(item);
        final Map<String, dynamic> mapping = _asMap(o['characterMapping']);
        final CharacterMapping characterMapping =
            CharacterMapping(_int(mapping['length']), 1);
        characterMapping._horizontalOffsets.clear();
        characterMapping._horizontalOffsets.addAll(
          _asList(mapping['horizontalOffsets']).map((Object? v) => _int(v)).toList(),
        );
        return RenderLineOutputWithOffset(
          characterMapping,
          _int(o['containsForeignElements']),
          _int(o['offset']),
        );
      }).toList();
      result = RenderLinesResult(
        _int(r['heightInLines']),
        _int(r['minWidthInPx']),
        _asList(r['viewLineCounts']).map((Object? v) => _int(v)).toList(),
        outputs,
        source,
      );
    }
    final DomElement domNode = nodes[spec['domNode'] as String]!;
    final Position? position = result.getModelPositionAt(domNode, _int(spec['offset']));
    state.positions.add(position?.toJson());
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final _ReplayState state = _ReplayState()
    ..trustedPolicy = config['trustedPolicy'] != false
    ..charWidth = _int(config['charWidth'], 2)
    ..foreign = _int(config['foreign'])
    ..ascii = config['ascii'] as bool?
    ..rtl = config['rtl'] as bool?
    ..columnResult = config['columnResult'] == null ? null : _int(config['columnResult'])
    ..options = <String, dynamic>{..._baseOptions, ..._asMap(config['options'])}
    ..editorSpec = <String, dynamic>{..._baseEditor, ..._asMap(config['editor'])}
    ..source = <String, dynamic>{..._baseSource, ..._asMap(config['source'])}
    ..decorations = _asList(config['decorations'])
        .map((Object? item) => _asMap(item))
        .toList()
    ..domTree = (_asList(config['domTree']).isEmpty
            ? _baseDomTree
            : _asList(config['domTree']))
        .map((Object? item) => _asMap(item))
        .toList();
  final Map<String, dynamic> editorConfig = _asMap(config['editor']);
  state.editorOptions = <String, dynamic>{
    ..._baseEditorOptions,
    ..._asMap(editorConfig['options']),
  };
  final Map<String, DomElement> nodes = _buildDom(state.domTree);
  nodes.putIfAbsent('dom', () => DomElement('dom'));
  _replayState = state;
  state.policy = createTrustedTypesPolicy('diffEditorWidget', <String, Object?>{
    'createHTML': (String value) => value,
  });
  final List<Object?> snapshots = <Object?>[_snapshot(state, 'init')];
  for (final Object? rawStep in _asList(config['steps'])) {
    final Map<String, dynamic> step = _asMap(rawStep);
    _applyStep(step, state, nodes);
    snapshots.add(_snapshot(state, step['label'] as String));
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> replayScenario(
  String category,
  Map<String, dynamic> config,
) {
  _replayState = _ReplayState();
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>[
          'LineSource',
          'RenderLinesResult',
          'RenderOptions',
          'renderLines',
        ],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
