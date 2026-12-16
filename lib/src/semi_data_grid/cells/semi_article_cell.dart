import 'package:flutter/material.dart';

import '../internal/data_grid/render/semi_draw_text.dart';
import '../internal/data_grid/semi_types.dart';
import '../internal/data_grid_overlay_editor/private/semi_markdown_view.dart';
import 'semi_cell_types.dart';

/// `ArticleCellProps` (`article-cell-types.ts:3-6`).
@immutable
class SemiArticleCellData {
  const SemiArticleCellData({required this.markdown});

  final String markdown;

  SemiArticleCellData copyWith({String? markdown}) =>
      SemiArticleCellData(markdown: markdown ?? this.markdown);
}

/// `ArticleCell` (`article-cell-types.ts:8`).
class SemiArticleCell extends SemiCustomCell<SemiArticleCellData> {
  const SemiArticleCell({
    required SemiArticleCellData data,
    bool readonly = false,
    super.allowOverlay,
    super.lastUpdated,
    super.style,
    super.themeOverride,
    super.span,
    super.contentAlign,
    super.cursor,
    super.activationBehaviorOverride,
  }) : super(data: data, copyData: '', readonly: readonly);

  @override
  SemiArticleCell withSpan(SemiSpan span) => SemiArticleCell(
    data: data,
    readonly: readonly,
    allowOverlay: allowOverlay,
    lastUpdated: lastUpdated,
    style: style,
    themeOverride: themeOverride,
    span: span,
    contentAlign: contentAlign,
    cursor: cursor,
    activationBehaviorOverride: activationBehaviorOverride,
  );
}

/// `ArticleCell` renderer (`article-cell.tsx:6-48`).
class SemiArticleCellRenderer extends SemiCustomRenderer<SemiArticleCellData> {
  const SemiArticleCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiArticleCellData;

  @override
  SemiArticleCellData? onPasteData(String toPaste, SemiArticleCellData data) =>
      data.copyWith(markdown: toPaste);

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiArticleCellData>;
    var data = cell.data.markdown;
    if (data.contains('\n')) {
      data = data.split(RegExp(r'\r?\n')).first;
    }
    final max = args.rect.width / 4;
    if (data.length > max) data = data.substring(0, max.toInt());
    drawTextCell(args, data);
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor(
      (props) => _SemiArticleEditor(props: props),
      disablePadding: true,
    );
  }
}

class _SemiArticleEditor extends StatefulWidget {
  const _SemiArticleEditor({required this.props});

  final SemiEditorProps props;

  @override
  State<_SemiArticleEditor> createState() => _SemiArticleEditorState();
}

class _SemiArticleEditorState extends State<_SemiArticleEditor> {
  late final SemiCustomCell<SemiArticleCellData> _cell;
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _cell = widget.props.value as SemiCustomCell<SemiArticleCellData>;
    _controller = TextEditingController(text: _cell.data.markdown);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_cell.readonly) {
      return SizedBox(
        width: 360,
        height: 280,
        child: SingleChildScrollView(
          child: SemiMarkdownView(data: _cell.data.markdown),
        ),
      );
    }
    return SizedBox(
      width: 360,
      height: 300,
      child: Column(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
              ),
              onChanged: (text) => widget.props.onChange(
                _cell.copyWith(data: _cell.data.copyWith(markdown: text)),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => widget.props.onFinishedEditing(null, null),
                child: const Text('Close'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => widget.props.onFinishedEditing(
                  _cell.copyWith(
                    data: _cell.data.copyWith(markdown: _controller.text),
                  ),
                  null,
                ),
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
