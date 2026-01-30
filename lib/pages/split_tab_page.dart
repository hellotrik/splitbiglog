import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/log_split_service.dart';
import '../utils/last_directory.dart';

/// 大日志切割页：选择文件、输出目录、切割方式与参数、执行并展示进度与结果
class SplitTabPage extends StatefulWidget {
  const SplitTabPage({super.key, this.onFileSelected});

  /// 用户选择文件后回调，供主页传给编码转换页（使用切割页文件）
  final void Function(String? path)? onFileSelected;

  @override
  State<SplitTabPage> createState() => _SplitTabPageState();
}

class _SplitTabPageState extends State<SplitTabPage> {
  String? _selectedPath;
  String? _outputDir;
  /// 指定输出文件夹时，分片保存到该子目录下，默认 splitout，可修改
  final TextEditingController _splitOutSubdirController =
      TextEditingController(text: 'splitout');
  SplitMode _mode = SplitMode.bySizeMb;
  final TextEditingController _valueController = TextEditingController(text: '5');
  bool _running = false;
  double _progress = 0;
  int _partIndex = 0;
  SplitResult? _result;

  @override
  void dispose() {
    _valueController.dispose();
    _splitOutSubdirController.dispose();
    super.dispose();
  }

  /// 子目录名：去除首尾空白和路径分隔符，空则返回 splitout
  String _getSplitOutSubdir() {
    final s = _splitOutSubdirController.text
        .trim()
        .replaceAll(RegExp(r'[/\\]'), '');
    return s.isEmpty ? 'splitout' : s;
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

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
      allowMultiple: false,
      dialogTitle: '选择要切割的日志文件',
      initialDirectory: lastDirectoryForFilePick,
    );
    final path = result?.files.singleOrNull?.path;
    if (path == null || path.isEmpty) {
      if (result != null && result.files.isNotEmpty) {
        _showSnack('无法获取文件路径，请确认应用有访问该文件的权限（如 macOS 需在“系统设置-隐私与安全性”中允许）');
      }
      return;
    }
    updateLastDirectoryFromFile(path);
    setState(() {
      _selectedPath = path;
      _result = null;
    });
    widget.onFileSelected?.call(path);
    _showSnack('已选择: ${p.basename(path)}');
  }

  Future<void> _pickOutputDir() async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择切割后的文件保存位置',
      initialDirectory: lastDirectoryForFilePick,
    );
    if (path == null || path.isEmpty) return;
    updateLastDirectoryFromDir(path);
    setState(() => _outputDir = path);
    _showSnack('输出目录: ${p.basename(path)}');
  }

  Future<void> _startSplit() async {
    if (_selectedPath == null) return;
    final value = int.tryParse(_valueController.text);
    if (value == null || value < 1) {
      _showSnack('请输入有效的切割值（正整数）');
      return;
    }
    setState(() {
      _running = true;
      _progress = 0;
      _partIndex = 0;
      _result = null;
    });

    final effectiveOutputDir = _outputDir != null
        ? p.join(_outputDir!, _getSplitOutSubdir())
        : null;
    final result = await splitLogFile(
      inputPath: _selectedPath!,
      mode: _mode,
      value: value,
      outputDir: effectiveOutputDir,
      onProgress: (bytesRead, totalBytes, partIndex) {
        if (!mounted) return;
        setState(() {
          _partIndex = partIndex;
          _progress = totalBytes != null && totalBytes > 0
              ? bytesRead / totalBytes
              : 0;
        });
      },
    );

    if (!mounted) return;
    setState(() {
      _running = false;
      _result = result;
    });
    if (result.success) {
      _showSnack('切割完成，共 ${result.outputPaths.length} 个分片');
    } else {
      _showSnack(result.errorMessage ?? '切割失败');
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
              const SizedBox(height: 24),
              _buildOutputDirSection(),
              const SizedBox(height: 24),
              _buildModeSection(),
              const SizedBox(height: 24),
              _buildActionSection(),
              if (_running) ...[
                const SizedBox(height: 24),
                _buildProgressSection(),
              ],
              if (_result != null) ...[
                const SizedBox(height: 24),
                _buildResultSection(),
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
              '日志文件',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _selectedPath != null
                        ? p.basename(_selectedPath!)
                        : '未选择文件',
                    style: Theme.of(context).textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _running ? null : _pickFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 20),
                  label: const Text('选择文件'),
                ),
              ],
            ),
            if (_selectedPath != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SelectableText(
                  _selectedPath!,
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

  Widget _buildOutputDirSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '输出文件夹',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _outputDir != null
                        ? _outputDir!
                        : '未选择（将保存到源文件同目录）',
                    style: Theme.of(context).textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.tonalIcon(
                  onPressed: _running ? null : _pickOutputDir,
                  icon: const Icon(Icons.folder_outlined, size: 20),
                  label: const Text('选择'),
                ),
              ],
            ),
            if (_outputDir != null) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _splitOutSubdirController,
                decoration: const InputDecoration(
                  labelText: '子目录名',
                  border: OutlineInputBorder(),
                  hintText: 'splitout',
                ),
                enabled: !_running,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModeSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '切割方式',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<SplitMode>(
              segments: const [
                ButtonSegment(
                  value: SplitMode.bySizeMb,
                  label: Text('按大小 (MB)'),
                  icon: Icon(Icons.storage_outlined),
                ),
                ButtonSegment(
                  value: SplitMode.byLines,
                  label: Text('按行数'),
                  icon: Icon(Icons.format_list_numbered_outlined),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: _running
                  ? null
                  : (Set<SplitMode> selected) {
                      setState(() => _mode = selected.first);
                    },
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _valueController,
              decoration: InputDecoration(
                labelText: _mode == SplitMode.bySizeMb ? '每片最大 (MB)' : '每片最大行数',
                border: const OutlineInputBorder(),
                suffixText: _mode == SplitMode.bySizeMb ? 'MB' : '行',
              ),
              keyboardType: TextInputType.number,
              enabled: !_running,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionSection() {
    return FilledButton.icon(
      onPressed: _running || _selectedPath == null ? null : _startSplit,
      icon: _running
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Theme.of(context).colorScheme.onPrimary,
              ),
            )
          : const Icon(Icons.call_split),
      label: Text(_running ? '切割中…' : '开始切割'),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
      ),
    );
  }

  Widget _buildProgressSection() {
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
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 8),
            Text(
              '当前分片: $_partIndex',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultSection() {
    final r = _result!;
    if (!r.success) {
      return Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.error_outline, color: Theme.of(context).colorScheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Text(
                    '失败',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SelectableText(
                r.errorMessage ?? '',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_outline, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  '已生成 ${r.outputPaths.length} 个分片',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                ),
              ],
            ),
            if (r.bytesRead != null || r.linesRead != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  [
                    if (r.bytesRead != null) '${(r.bytesRead! / (1024 * 1024)).toStringAsFixed(2)} MB',
                    if (r.linesRead != null) '${r.linesRead} 行',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: r.outputPaths.length,
                itemBuilder: (context, i) {
                  return ListTile(
                    dense: true,
                    leading: Text('${i + 1}', style: Theme.of(context).textTheme.bodySmall),
                    title: Text(
                      p.basename(r.outputPaths[i]),
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
