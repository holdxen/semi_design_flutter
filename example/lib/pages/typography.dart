import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

class TypographyPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        spacing: 50,
        children: [
          Column(
            spacing: 16,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SemiTitle("h1. Semi Design", heading: 1),
              SemiTitle("h2. Semi Design", heading: 2),
              SemiTitle("h3. Semi Design", heading: 3),
              SemiTitle("h4. Semi Design", heading: 4),
              SemiTitle("h5. Semi Design", heading: 5),
              SemiTitle("h6. Semi Design", heading: 6),
            ],
          ),
          Column(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              //
              SemiText("Text"),
              SemiText("Secondary", type: SemiTextType.secondary),
              SemiText("Tertiary", type: SemiTextType.tertiary),
              SemiText("Quaternary", type: SemiTextType.quaternary),
              SemiText("Warning", type: SemiTextType.warning),
              SemiText("Danger", type: SemiTextType.danger),
              SemiText("Success", type: SemiTextType.success),
              SemiText("Disabled", disabled: true),
              SemiText("Default Mark", mark: true),
              SemiText("Example code", code: true),
              SemiText("Underline", underline: true),
              SemiText("Deleted", delete: true),
              SemiText("Strong", strong: true),
            ],
          ),
          Column(
            children: [
              //
              SemiText("链接文本", link: SemiTextLink(onTap: () {})),
              SemiText("打开网站", link: SemiTextLink(onTap: () {})),
            ],
          ),
          const _SelectableSection(),
          const _CopyableSection(),
        ],
      ),
    );
  }
}

/// Selectable text: drag to select, then right-click or press Ctrl/⌘+C.
class _SelectableSection extends StatefulWidget {
  const _SelectableSection();

  @override
  State<_SelectableSection> createState() => _SelectableSectionState();
}

class _SelectableSectionState extends State<_SelectableSection> {
  String _status = '';

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SemiTitle("可选中的文本", heading: 5),
        SemiText(
          "拖拽选中这段文字，右键或 Ctrl/⌘+C 复制。",
          selectable: true,
          onCopy: (text) => setState(() => _status = "已复制：$text"),
        ),
        SemiParagraph("段落同样支持选中；触摸设备上长按打开菜单。", selectable: true),
        SemiText(
          "链接：点击打开，拖拽选中",
          selectable: true,
          link: SemiTextLink(onTap: () {}),
        ),
        if (_status.isNotEmpty)
          SemiText(
            _status,
            type: SemiTextType.secondary,
            size: SemiTextSize.small,
          ),
      ],
    );
  }
}

/// One-click copy: the trailing icon copies the whole text.
class _CopyableSection extends StatelessWidget {
  const _CopyableSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SemiTitle("一键复制", heading: 5),
        SemiText("点击文字后面的图标复制整段。", copyable: true),
        SemiParagraph(
          "复制的内容可以与显示的文字不同。",
          copyable: SemiCopyableConfig(content: "实际写入剪贴板的内容"),
        ),
        SemiText("链接带复制图标", copyable: true, link: SemiTextLink(onTap: () {})),
      ],
    );
  }
}
