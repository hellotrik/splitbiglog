import 'package:flutter/material.dart';

import 'data_pwd_crypto_tab_page.dart';
import 'encoding_convert_tab_page.dart';
import 'split_tab_page.dart';

/// 主页：Tab 切换「大日志切割」「文本编码转换」「数据库密码加解密」
/// 切割页选中的文件路径会传给编码转换页，供「使用切割页文件」使用
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  /// 切割页当前选中的文件路径，供编码转换页「使用切割页文件」
  String? _selectedPathFromSplitTab;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('大日如来咒'),
        centerTitle: true,
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.call_split), text: '大日志切割'),
            Tab(icon: Icon(Icons.translate), text: '文本编码转换'),
            Tab(icon: Icon(Icons.lock_outline), text: '密码加解密'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          SplitTabPage(
            onFileSelected: (path) {
              setState(() => _selectedPathFromSplitTab = path);
            },
          ),
          EncodingConvertTabPage(selectedPathFromSplitTab: _selectedPathFromSplitTab),
          const DataPwdCryptoTabPage(),
        ],
      ),
    );
  }
}
