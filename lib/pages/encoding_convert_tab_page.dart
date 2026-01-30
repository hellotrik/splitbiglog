import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/encoding_convert_service.dart';
import '../utils/last_directory.dart';

/// 输出模式：覆盖原文件 或 输出到目标目录（子目录+文件名公式）
enum _OutputMode { overwriteOriginal, targetDirectory }

/// 文本编码转换页：单文件/批量、原/目标编码、覆盖或输出到目标目录、预览、确认转换
class EncodingConvertTabPage extends StatefulWidget {
  const EncodingConvertTabPage({super.key, this.selectedPathFromSplitTab});

  /// 切割页当前选中的文件路径，用于「使用切割页文件」
  final String? selectedPathFromSplitTab;

  @override
  State<EncodingConvertTabPage> createState() => _EncodingConvertTabPageState();
}

class _EncodingConvertTabPageState extends State<EncodingConvertTabPage> {
  /// 待转换文件列表，支持单文件或批量
  List<String> _convertFilePaths = [];
  /// 单文件时用户指定的保存路径（覆盖时可为空）
  String? _outputPath;
  _OutputMode _outputMode = _OutputMode.overwriteOriginal;
  String? _outputDir;
  final TextEditingController _outputSubdirController = TextEditingController(text: 'converted');
  final TextEditingController _outputFormulaController = TextEditingController(text: '{name}.converted{ext}');
  String _sourceEncodingDisplay = 'GBK / GB2312';
  String _targetEncodingDisplay = 'UTF-8';
  EncodingPreviewResult? _previewResult;
  bool _convertRunning = false;
  int _convertBytesRead = 0;
  int? _convertTotalBytes;
  int _convertBytesWritten = 0;
  int _convertCurrentIndex = 0;
  EncodingConvertResult? _convertResult;
  BatchConvertResult? _batchResult;
  static final List<String> _encodingNames = getSupportedEncodingDisplayNames();

  @override
  void dispose() {
    _outputSubdirController.dispose();
    _outputFormulaController.dispose();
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

  /// 先选所在文件夹（获得读写权限），再选单个文件
  Future<void> _pickConvertFile() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择要转换的文件所在文件夹（选完后将获得该文件夹读写权限，可直接覆盖）',
      initialDirectory: lastDirectoryForFilePick,
    );
    if (dir == null || dir.isEmpty) return;
    updateLastDirectoryFromDir(dir);
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
      allowMultiple: false,
      dialogTitle: '选择要转换的文件',
      initialDirectory: dir,
    );
    final path = result?.files.singleOrNull?.path;
    if (path == null || path.isEmpty) return;
    updateLastDirectoryFromFile(path);
    setState(() {
      _convertFilePaths = [path];
      _outputPath = null;
      _previewResult = null;
      _convertResult = null;
      _batchResult = null;
    });
    _showSnack('已选择: ${p.basename(path)}');
  }

  /// 先选所在文件夹（获得读写权限），再选多个文件，支持批量转换
  Future<void> _pickConvertFilesBatch() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择要转换的文件所在文件夹（选完后将获得该文件夹读写权限）',
      initialDirectory: lastDirectoryForFilePick,
    );
    if (dir == null || dir.isEmpty) return;
    updateLastDirectoryFromDir(dir);
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
      allowMultiple: true,
      dialogTitle: '选择要转换的文件（可多选）',
      initialDirectory: dir,
    );
    final paths = result?.files.map((e) => e.path).where((path) => path != null && path.isNotEmpty).cast<String>().toList() ?? [];
    if (paths.isEmpty) return;
    if (paths.isNotEmpty) updateLastDirectoryFromFile(paths.first);
    setState(() {
      _convertFilePaths = paths;
      _outputPath = null;
      _previewResult = null;
      _convertResult = null;
      _batchResult = null;
    });
    _showSnack('已选择 ${paths.length} 个文件');
  }

  /// 单文件时选择另存为路径
  Future<void> _pickOutputPath() async {
    if (_convertFilePaths.isEmpty) {
      _showSnack('请先选择要转换的文件');
      return;
    }
    final firstPath = _convertFilePaths.first;
    final initialDir = lastDirectoryForFilePick ?? p.dirname(firstPath);
    final suggestedName = _outputPath == null
        ? p.basename(firstPath)
        : '${p.basenameWithoutExtension(firstPath)}.converted${p.extension(firstPath)}';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: _outputPath == null
          ? '选择保存位置以覆盖原文件（已预填原目录与文件名，直接点保存即可）'
          : '选择转换后文件的保存位置',
      fileName: suggestedName,
      initialDirectory: initialDir,
    );
    if (path == null || path.isEmpty) return;
    updateLastDirectoryFromFile(path);
    setState(() {
      _outputPath = path;
      _convertResult = null;
      _batchResult = null;
    });
    _showSnack('保存位置: ${p.basename(path)}');
  }

  void _useSelectedFileForConvert() {
    if (widget.selectedPathFromSplitTab == null) {
      _showSnack('请先在「大日志切割」页选择文件');
      return;
    }
    setState(() {
      _convertFilePaths = [widget.selectedPathFromSplitTab!];
      _previewResult = null;
      _convertResult = null;
      _batchResult = null;
    });
    _showSnack('已使用: ${p.basename(widget.selectedPathFromSplitTab!)}');
  }

  Future<void> _runPreview() async {
    if (_convertFilePaths.isEmpty) {
      _showSnack('请先选择要转换的文件');
      return;
    }
    setState(() => _previewResult = null);
    final firstPath = _convertFilePaths.first;
    final result = await previewEncodingConversion(
      filePath: firstPath,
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
    if (_convertFilePaths.isEmpty) {
      _showSnack('请先选择要转换的文件');
      return;
    }
    if (_outputMode == _OutputMode.targetDirectory && (_outputDir == null || _outputDir!.isEmpty)) {
      _showSnack('请选择目标目录');
      return;
    }
    setState(() {
      _convertRunning = true;
      _convertBytesRead = 0;
      _convertTotalBytes = null;
      _convertBytesWritten = 0;
      _convertCurrentIndex = 0;
      _convertResult = null;
      _batchResult = null;
    });
    final sourceName = getEncodingNameByDisplayName(_sourceEncodingDisplay);
    final targetName = getEncodingNameByDisplayName(_targetEncodingDisplay);
    final subdir = _outputSubdirController.text.trim().replaceAll(RegExp(r'[/\\]'), '').isEmpty
        ? 'converted'
        : _outputSubdirController.text.trim().replaceAll(RegExp(r'[/\\]'), '');
    final formula = _outputFormulaController.text.trim().isEmpty
        ? '{name}.converted{ext}'
        : _outputFormulaController.text.trim();
    final outputPaths = <String>[];
    final failures = <({String inputPath, String errorMessage})>[];

    String? outDir;
    if (_outputMode == _OutputMode.targetDirectory && _outputDir != null) {
      outDir = p.join(_outputDir!, subdir);
      await Directory(outDir).create(recursive: true);
    }
    for (var i = 0; i < _convertFilePaths.length; i++) {
      if (!mounted) break;
      final inputPath = _convertFilePaths[i];
      setState(() => _convertCurrentIndex = i + 1);
      String? outputPath;
      if (outDir != null) {
        final baseName = p.basenameWithoutExtension(inputPath);
        final ext = p.extension(inputPath);
        final newName = formatOutputFileName(baseName, ext, formula);
        outputPath = p.join(outDir, newName);
      } else if (_convertFilePaths.length == 1 && _outputPath != null) {
        outputPath = _outputPath;
      }
      final result = await convertFileEncoding(
        inputPath: inputPath,
        sourceEncodingName: sourceName,
        targetEncodingName: targetName,
        outputPath: outputPath,
        onProgress: (bytesRead, totalBytes, bytesWritten) {
          if (!mounted) return;
          setState(() {
            _convertBytesRead = bytesRead;
            _convertTotalBytes = totalBytes;
            _convertBytesWritten = bytesWritten;
          });
        },
      );
      if (result.success && result.outputPath != null) {
        outputPaths.add(result.outputPath!);
      } else {
        failures.add((inputPath: inputPath, errorMessage: result.errorMessage ?? '未知错误'));
      }
    }

    if (!mounted) return;
    setState(() {
      _convertRunning = false;
      _convertResult = _convertFilePaths.length == 1
          ? (failures.isEmpty
              ? EncodingConvertResult(success: true, outputPath: outputPaths.isNotEmpty ? outputPaths.single : null)
              : EncodingConvertResult(success: false, errorMessage: failures.single.errorMessage))
          : null;
      _batchResult = _convertFilePaths.length > 1
          ? BatchConvertResult(
              successCount: outputPaths.length,
              failCount: failures.length,
              outputPaths: outputPaths,
              failures: failures,
            )
          : null;
    });
    if (_convertFilePaths.length == 1) {
      if (failures.isEmpty) {
        _showSnack('转换完成，已写入: ${p.basename(outputPaths.single)}');
      } else {
        _showSnack(failures.single.errorMessage);
      }
    } else {
      _showSnack('批量完成：成功 ${outputPaths.length} 个，失败 ${failures.length} 个');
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
              if (_batchResult != null) ...[
                const SizedBox(height: 12),
                _buildBatchResultSection(),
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
                if (widget.selectedPathFromSplitTab != null) ...[
                  TextButton(
                    onPressed: _convertRunning ? null : _useSelectedFileForConvert,
                    child: const Text('使用切割页文件'),
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton.tonalIcon(
                  onPressed: _convertRunning ? null : _pickConvertFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 20),
                  label: const Text('选择文件'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: _convertRunning ? null : _pickConvertFilesBatch,
                  icon: const Icon(Icons.folder_open, size: 20),
                  label: const Text('选择多个文件'),
                ),
              ],
            ),
            if (_convertFilePaths.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '先选文件夹获写入权限，再选单个或批量文件。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                  maxLines: 1,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _convertFilePaths.length == 1
                      ? p.basename(_convertFilePaths.first)
                      : '已选 ${_convertFilePaths.length} 个文件',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            if (_convertFilePaths.length > 1)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 100),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _convertFilePaths.length,
                  itemBuilder: (context, i) => Text(
                    p.basename(_convertFilePaths[i]),
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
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
              '输出方式',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<_OutputMode>(
              segments: const [
                ButtonSegment(value: _OutputMode.overwriteOriginal, label: Text('覆盖原文件'), icon: Icon(Icons.edit_note)),
                ButtonSegment(value: _OutputMode.targetDirectory, label: Text('输出到目标目录'), icon: Icon(Icons.folder_outlined)),
              ],
              selected: {_outputMode},
              onSelectionChanged: _convertRunning
                  ? null
                  : (Set<_OutputMode> s) {
                      setState(() => _outputMode = s.first);
                    },
            ),
            if (_outputMode == _OutputMode.overwriteOriginal) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _convertFilePaths.length == 1 && _outputPath != null
                          ? _outputPath!
                          : '未选则覆盖原文件',
                      style: Theme.of(context).textTheme.bodyMedium,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                    ),
                  ),
                  if (_convertFilePaths.length == 1) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _convertRunning ? null : _pickOutputPath,
                      icon: const Icon(Icons.save_outlined, size: 20),
                      label: const Text('选择保存位置'),
                    ),
                  ],
                ],
              ),
            ],
            if (_outputMode == _OutputMode.targetDirectory) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _outputDir ?? '未选择目标目录',
                      style: Theme.of(context).textTheme.bodyMedium,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _convertRunning
                        ? null
                        : () async {
                            final dir = await FilePicker.platform.getDirectoryPath(
                              dialogTitle: '选择输出目标目录',
                              initialDirectory: lastDirectoryForFilePick,
                            );
                            if (dir != null && dir.isNotEmpty) {
                              updateLastDirectoryFromDir(dir);
                              setState(() => _outputDir = dir);
                            }
                          },
                    icon: const Icon(Icons.folder_outlined, size: 20),
                    label: const Text('选择目标目录'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _outputSubdirController,
                decoration: const InputDecoration(
                  labelText: '子目录名',
                  border: OutlineInputBorder(),
                  isDense: true,
                  hintText: 'converted',
                ),
                enabled: !_convertRunning,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _outputFormulaController,
                decoration: const InputDecoration(
                  labelText: '新文件名公式',
                  border: OutlineInputBorder(),
                  isDense: true,
                  hintText: '{name}.converted{ext}',
                  helperText: '{name} 原名 {ext} 扩展名',
                ),
                enabled: !_convertRunning,
              ),
            ],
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
          onPressed: _convertRunning || _convertFilePaths.isEmpty ? null : _runPreview,
          icon: const Icon(Icons.preview_outlined, size: 20),
          label: const Text('转换预览'),
        ),
        const SizedBox(width: 12),
        FilledButton.icon(
          onPressed: _convertRunning || _convertFilePaths.isEmpty ? null : _runConvert,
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
    final total = _convertFilePaths.length;
    final current = _convertCurrentIndex;
    final currentFile = current > 0 && current <= total ? p.basename(_convertFilePaths[current - 1]) : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              total > 1 ? '进度（$current / $total）' : '进度',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            if (total > 1 && currentFile.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '当前: $currentFile',
                  style: Theme.of(context).textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: total > 1
                  ? (current - 1) / total + (_convertTotalBytes != null && _convertTotalBytes! > 0 ? (_convertBytesRead / _convertTotalBytes!) / total : 0)
                  : (_convertTotalBytes != null && _convertTotalBytes! > 0 ? _convertBytesRead / _convertTotalBytes! : null),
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

  Widget _buildBatchResultSection() {
    final r = _batchResult!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_outline, color: Theme.of(context).colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  '批量完成：成功 ${r.successCount} 个，失败 ${r.failCount} 个',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                ),
              ],
            ),
            if (r.failures.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('失败项：', style: Theme.of(context).textTheme.labelSmall),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 120),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: r.failures.length,
                  itemBuilder: (context, i) {
                    final f = r.failures[i];
                    return SelectableText(
                      '${p.basename(f.inputPath)}: ${f.errorMessage}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.error,
                          ),
                      maxLines: 2,
                    );
                  },
                ),
              ),
            ],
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
