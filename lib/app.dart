import 'package:flutter/material.dart';

import 'pages/home_page.dart';

/// 应用根：大日志切割 + 文本编码转换桌面工具
/// 主题采用深色+青色强调，功能通过 Tab 切换
class SplitBiglogApp extends StatelessWidget {
  const SplitBiglogApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '大日如来咒',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00BCD4),
          brightness: Brightness.dark,
          primary: const Color(0xFF00BCD4),
        ),
      ),
      home: const HomePage(),
    );
  }
}
