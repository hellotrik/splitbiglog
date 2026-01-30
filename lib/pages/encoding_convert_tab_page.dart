import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/encoding_convert_service.dart';

/// 文本编码转换页：选择文件、原/目标编码、预览、确认转换
class EncodingConvertTabPage extends StatefulWidget {
  const EncodingConvertTabPage({super.key, this.selectedPathFromSplitTab});

  /// 切割页当前选中的文件路径，用于「使用切割页文件」
  final String? selectedPathFromSplitTab;

  @override
  State<EncodingConvertTabPage> createState() => _EncodingConvertTabPageState();
}

class _EncodingConvertTabPageState extends State<EncodingConvertTabPage> {
  String? _convertFilePath;
  /// 用户通过「选择保存位置」选定的输出路径，避免 macOS 无写入权限
  String? _outputPath;
  String _sourceEncodingDisplay = 'GBK / GB2312';
  String _targetEncodingDisplay = 'UTF-8';
  EncodingPreviewResult? _previewResult;
  bool _convertRunning = false;
  int _convertBytesRead = 0;
  int? _convertTotalBytes;
  int _convertBytesWritten = 0;
  EncodingConvertResult? _convertResult;
  static final List<String> _encodingNames = getSupportedEncodingDisplayNames();

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  /// 先选所在文件夹（获得该文件夹读写权限），再选文件；这样可直接覆盖，无需保存对话框
  Future<void> _pickConvertFile() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择要转换的文件所在文件夹（选完后将获得该文件夹读写权限，可直接覆盖）',
    );
    if (dir == null || dir.isEmpty) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
      allowMultiple: false,
      dialogTitle: '选择要转换的文件',
      initialDirectory: dir,
    );
    final path = result?.files.singleOrNull?.path;
    if (path == null || path.isEmpty) return;
    setState(() {
      _convertFilePath = path;
      _outputPath = null;
      _previewResult = null;
      _convertResult = null;
    });
    _showSnack('已选择: ${p.basename(path)}（已获该文件夹写入权限，可直接覆盖）');
  }

  /// 选择另存为路径；若已用「选择文件」选过（保存对话框）则已有写入权限，可不选
  Future<void> _pickOutputPath() async {
    if (_convertFilePath == null) {
      _showSnack('请先选择要转换的文件');
      return;
    }
    final initialDir = p.dirname(_convertFilePath!);
    final suggestedName = _outputPath == null
        ? p.basename(_convertFilePath!)
        : '${p.basenameWithoutExtension(_convertFilePath!)}.converted${p.extension(_convertFilePath!)}';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: _outputPath == null
          ? '选择保存位置以覆盖原文件（已预填原目录与文件名，直接点保存即可）'
          : '选择转换后文件的保存位置',
      fileName: suggestedName,
      initialDirectory: initialDir,
    );
    if (path == null || path.isEmpty) return;
    setState(() {
      _outputPath = path;
      _convertResult = null;
    });
    _showSnack('保存位置: ${p.basename(path)}');
  }

  void _useSelectedFileForConvert() {
    if (widget.selectedPathFromSplitTab == null) {
      _showSnack('请先在「大日志切割」页选择文件');
      return;
    }
    setState(() {
      _convertFilePath = widget.selectedPathFromSplitTab;
      _previewResult = null;
      _convertResult = null;
    });
    _showSnack('已使用: ${p.basename(widget.selectedPathFromSplitTab!)}');
  }

  Future<void> _runPreview() async {
    if (_convertFilePath == null) {
      _showSnack('请先选择要转换的文件');
      return;
    }
    setState(() => _previewResult = null);
    final result = await previewEncodingConversion(
      filePath: _convertFilePath!,
      sourceEncodingName: getEncodingNameByDisplayName(_sourceEncodingDisplay),
      targetEncodingName: getEncodingNameByDisplayName(_targetEncodingDisplay),
    );
    if (!mounted) return;
    setState(() => _previewResult = result);
    if (result.previewError != null) {
      _showSnack(result.previewError!);
    }
  }

  Future<void> _runConvert() async {
    if (_convertFilePath == null) {
      _showSnack('请先选择要转换的文件');
      return;
    }
    setState(() {
      _convertRunning = true;
      _convertBytesRead = 0;
      _convertTotalBytes = null;
      _convertBytesWritten = 0;
      _convertResult = null;
    });
    final result = await convertFileEncoding(
      inputPath: _convertFilePath!,
      sourceEncodingName: getEncodingNameByDisplayName(_sourceEncodingDisplay),
      targetEncodingName: getEncodingNameByDisplayName(_targetEncodingDisplay),
      outputPath: _outputPath,
      onProgress: (bytesRead, totalBytes, bytesWritten) {
        if (!mounted) return;
        setState(() {
          _convertBytesRead = bytesRead;
          _convertTotalBytes = totalBytes;
          _convertBytesWritten = bytesWritten;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _convertRunning = false;
      _convertResult = result;
    });
    if (result.success) {
      _showSnack('转换完成，已写入: ${p.basename(result.outputPath!)}');
    } else {
      _showSnack(result.errorMessage ?? '转换失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildFileSection(),
              const SizedBox(height: 16),
              _buildOutputSection(),
              const SizedBox(height: 16),
              _buildEncodingSection(),
              const SizedBox(height: 12),
              _buildActionSection(),
              if (_previewResult != null) ...[
                const SizedBox(height: 12),
                _buildPreviewSection(),
              ],
              if (_convertRunning) ...[
                const SizedBox(height: 12),
                _buildConvertProgressSection(),
              ],
              if (_convertResult != null && !_convertResult!.success) ...[
                const SizedBox(height: 12),
                _buildConvertErrorSection(),
              ],
              if (_convertResult != null && _convertResult!.success) ...[
                const SizedBox(height: 12),
                _buildConvertSuccessSection(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '要转换的文件',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _convertFilePath != null
                        ? p.basename(_convertFilePath!)
                        : '未选择文件',
                    style: Theme.of(context).textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.selectedPathFromSplitTab != null) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _convertRunning ? null : _useSelectedFileForConvert,
                    child: const Text('使用切割页文件'),
                  ),
                ],
                FilledButton.tonalIcon(
                  onPressed: _convertRunning ? null : _pickConvertFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 20),
                  label: const Text('选择文件'),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '点「选择文件」先选所在文件夹（获得写入权限），再选具体文件，即可直接覆盖原文件。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                maxLines: 2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOutputSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '保存位置',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _outputPath != null
                        ? _outputPath!
                        : '未选择（将直接覆盖原文件）',
                    style: Theme.of(context).textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: _convertRunning ? null : _pickOutputPath,
                  icon: const Icon(Icons.save_outlined, size: 20),
                  label: const Text('选择保存位置'),
                ),
              ],
            ),
            if (_outputPath == null && _convertFilePath != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '未选时将覆盖原文件。若提示无写入权限：点「选择保存位置」→ 弹窗已预填原目录与文件名，直接点保存后再点「确认转换」即可覆盖。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                  maxLines: 3,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEncodingSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _sourceEncodingDisplay,
                decoration: const InputDecoration(
                  labelText: '原编码',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: _encodingNames
                    .map((name) => DropdownMenuItem(value: name, child: Text(name)))
                    .toList(),
                onChanged: _convertRunning
                    ? null
                    : (v) {
                        if (v != null) setState(() => _sourceEncodingDisplay = v);
                      },
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _targetEncodingDisplay,
                decoration: const InputDecoration(
                  labelText: '目标编码',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: _encodingNames
                    .map((name) => DropdownMenuItem(value: name, child: Text(name)))
                    .toList(),
                onChanged: _convertRunning
                    ? null
                    : (v) {
                        if (v != null) setState(() => _targetEncodingDisplay = v);
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionSection() {
    return Row(
      children: [
        FilledButton.tonalIcon(
          onPressed: _convertRunning || _convertFilePath == null ? null : _runPreview,
          icon: const Icon(Icons.preview_outlined, size: 20),
          label: const Text('转换预览'),
        ),
        const SizedBox(width: 12),
        FilledButton.icon(
          onPressed: _convertRunning || _convertFilePath == null ? null : _runConvert,
          icon: _convertRunning
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.check_circle_outline, size: 20),
          label: Text(_convertRunning ? '转换中…' : '确认转换'),
        ),
      ],
    );
  }

  Widget _buildPreviewSection() {
    final r = _previewResult!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '预览（前 ${r.sampleBytes} 字节 → 目标约 ${r.targetSampleBytes ?? 0} 字节）',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 140),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('原编码解码：', style: Theme.of(context).textTheme.labelSmall),
                    SelectableText(
                      r.sourcePreview.isEmpty ? '(空或解码失败)' : r.sourcePreview,
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 4,
                    ),
                    const SizedBox(height: 6),
                    Text('目标编码保存后效果：', style: Theme.of(context).textTheme.labelSmall),
                    SelectableText(
                      r.targetPreview.isEmpty ? '(空)' : r.targetPreview,
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 4,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConvertProgressSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '进度',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: _convertTotalBytes != null && _convertTotalBytes! > 0
                  ? _convertBytesRead / _convertTotalBytes!
                  : null,
            ),
            const SizedBox(height: 4),
            Text(
              '已读 ${(_convertBytesRead / 1024).toStringAsFixed(1)} KB · 已写 ${(_convertBytesWritten / 1024).toStringAsFixed(1)} KB',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConvertErrorSection() {
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          _convertResult!.errorMessage ?? '',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
          maxLines: 6,
        ),
      ),
    );
  }

  Widget _buildConvertSuccessSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline, color: Theme.of(context).colorScheme.primary, size: 18),
            const SizedBox(width: 8),
            Text(
              '已写入: ${p.basename(_convertResult!.outputPath!)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
