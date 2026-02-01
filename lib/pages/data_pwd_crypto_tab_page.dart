import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/data_pwd_crypto_service.dart';

/// 数据库密码加解密页：按 doc/数据库密码加解密算法.md 实现 DataPwd 加密/解密，
/// 密钥字符串可从界面设置，默认与 ServerTc.cfg 兼容。
class DataPwdCryptoTabPage extends StatefulWidget {
  const DataPwdCryptoTabPage({super.key});

  @override
  State<DataPwdCryptoTabPage> createState() => _DataPwdCryptoTabPageState();
}

class _DataPwdCryptoTabPageState extends State<DataPwdCryptoTabPage> {
  final TextEditingController _keyStrController = TextEditingController(text: defaultDataPwdKeyStr);
  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _outputController = TextEditingController();

  @override
  void dispose() {
    _keyStrController.dispose();
    _inputController.dispose();
    _outputController.dispose();
    super.dispose();
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, maxLines: 2, overflow: TextOverflow.ellipsis),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        margin: const EdgeInsets.only(bottom: 24, left: 24, right: 24),
        action: SnackBarAction(
          label: '关闭',
          onPressed: () => ScaffoldMessenger.of(context).hideCurrentSnackBar(),
        ),
      ),
    );
  }

  void _runEncrypt() {
    final plain = _inputController.text;
    if (plain.isEmpty) {
      _showSnack('请输入明文密码');
      return;
    }
    final base64Result = encryptDataPwd(plain, keyStr: _keyStrController.text.trim());
    if (base64Result == null) {
      _showSnack('加密失败');
      return;
    }
    setState(() => _outputController.text = base64Result);
    _showSnack('已加密，可复制到 DataPwd');
  }

  void _runDecrypt() {
    final base64Input = _inputController.text.trim();
    if (base64Input.isEmpty) {
      _showSnack('请输入 Base64 密文（DataPwd 值）');
      return;
    }
    final plainResult = decryptDataPwd(base64Input, keyStr: _keyStrController.text.trim());
    if (plainResult == null) {
      _showSnack('解密失败：Base64 无效或密文错误');
      return;
    }
    setState(() => _outputController.text = plainResult);
    _showSnack('已解密');
  }

  void _copyOutput() {
    final text = _outputController.text;
    if (text.isEmpty) {
      _showSnack('无内容可复制');
      return;
    }
    Clipboard.setData(ClipboardData(text: text));
    _showSnack('已复制到剪贴板');
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildToolbar(),
          const SizedBox(height: 12),
          Expanded(child: _buildSplitContent()),
        ],
      ),
    );
  }

  /// 顶部工具栏：密钥单行，桌面式紧凑
  Widget _buildToolbar() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          '密钥：',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: TextField(
            controller: _keyStrController,
            decoration: const InputDecoration(
              hintText: '默认 cy626324184',
              border: OutlineInputBorder(),
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            '明文→Base64 为加密；Base64→明文 为解密',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  /// 主体：左输入 | 中间按钮 | 右输出，桌面分栏布局
  Widget _buildSplitContent() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _buildInputPanel()),
        const SizedBox(width: 12),
        _buildActionsColumn(),
        const SizedBox(width: 12),
        Expanded(child: _buildOutputPanel()),
      ],
    );
  }

  Widget _buildInputPanel() {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Text(
              '输入（明文或 Base64 密文）',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextField(
                controller: _inputController,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                decoration: const InputDecoration(
                  hintText: '明文密码 或 DataPwd 的 Base64',
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.all(10),
                  isDense: true,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionsColumn() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.tonalIcon(
            onPressed: _runEncrypt,
            icon: const Icon(Icons.lock_outline, size: 18),
            label: const Text('加密'),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: _runDecrypt,
            icon: const Icon(Icons.lock_open_outlined, size: 18),
            label: const Text('解密'),
          ),
        ],
      ),
    );
  }

  Widget _buildOutputPanel() {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Text(
                  '输出',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _outputController.text.isEmpty ? null : _copyOutput,
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('复制'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextField(
                controller: _outputController,
                readOnly: true,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                decoration: const InputDecoration(
                  hintText: '加密或解密结果',
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.all(10),
                  isDense: true,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
