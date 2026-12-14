import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// SemiTabStrip 演示：只渲染 tab 条、不渲染 content。
///
/// 内容区由本页自己在条下方渲染（按当前选中键切换一段文字），用来演示
/// 「条与内容解耦」的用法。
class TabStripPage extends StatefulWidget {
  const TabStripPage({super.key});

  @override
  State<TabStripPage> createState() => _TabStripPageState();
}

class _TabStripPageState extends State<TabStripPage> {
  String _active = '1';
  String _status = '点击页签切换下方内容（内容由本页自己渲染，不在条内）。';

  static const List<SemiTabStripData> _tabs = [
    SemiTabStripData(itemKey: '1', tab: '文档'),
    SemiTabStripData(itemKey: '2', tab: '快速入门'),
    SemiTabStripData(itemKey: '3', tab: '禁用', disabled: true),
    SemiTabStripData(itemKey: '4', tab: '可关闭', closable: true),
  ];

  Widget _section(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SemiTitle(title, heading: 3),
      const SizedBox(height: 16),
      ...children,
    ],
  );

  Widget _demo(String label, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SemiText(label),
      const SizedBox(height: 6),
      child,
      const SizedBox(height: 16),
    ],
  );

  Widget _panel({required Widget child}) => SizedBox(
    width: 640,
    child: DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xFFF7F8FA)),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SemiText(_status, key: const ValueKey('tab-strip-status')),
          const SizedBox(height: 24),
          _section('只显示条（内容由调用方渲染）', [
            _demo(
              '受控选中 + 外部内容',
              _panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SemiTabStrip(
                      key: const ValueKey('tab-strip-line'),
                      tabList: _tabs,
                      activeKey: _active,
                      onChange: (key) => setState(() {
                        _active = key;
                        _status = 'onChange=$key';
                      }),
                      onTabClick: (key) => setState(() => _status = 'onTabClick=$key'),
                      onTabClose: (key) => setState(() => _status = 'onTabClose=$key'),
                    ),
                    const SizedBox(height: 12),
                    // 内容区完全由本页管理，SemiTabStrip 不参与。
                    SemiText('当前内容：$_active 号页签的内容（外部渲染）'),
                  ],
                ),
              ),
            ),
            _demo(
              '右侧附加内容',
              _panel(
                child: SemiTabStrip(
                  tabList: _tabs,
                  defaultActiveKey: '2',
                  tabBarExtraContent: const SemiButton('操作'),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 24),
          _section('形态', [
            _demo(
              '卡片（card）',
              _panel(
                child: SemiTabStrip(
                  tabList: _tabs,
                  type: SemiTabStripType.card,
                  defaultActiveKey: '1',
                ),
              ),
            ),
            _demo(
              '按钮（button）',
              _panel(
                child: SemiTabStrip(
                  tabList: _tabs,
                  type: SemiTabStripType.button,
                  defaultActiveKey: '2',
                ),
              ),
            ),
            _demo(
              '斜线（slash）',
              _panel(
                child: SemiTabStrip(
                  tabList: _tabs,
                  type: SemiTabStripType.slash,
                  defaultActiveKey: '1',
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}
