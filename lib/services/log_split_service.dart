import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

/// 切割模式：按文件大小（MB）或按每个分片的行数
enum SplitMode {
  /// 按每个分片的最大字节数（MB）切割
  bySizeMb,
  /// 按每个分片的最大行数切割
  byLines,
}

/// 单次切割的结果摘要，用于 UI 展示和错误处理
class SplitResult {
  const SplitResult({
    required this.success,
    this.outputPaths = const [],
    this.errorMessage,
    this.bytesRead,
    this.linesRead,
  });

  final bool success;
  final List<String> outputPaths;
  final String? errorMessage;
  final int? bytesRead;
  final int? linesRead;
}

/// 切割进度回调：已读取字节数、总字节数（可选）、当前分片索引
typedef SplitProgressCallback = void Function(int bytesRead, int? totalBytes, int partIndex);

/// 根据 [mode] 和 [value] 将 [inputPath] 切割成多个文件，输出到 [outputDir]。
/// [outputDir] 为空时使用输入文件所在目录。
/// [onProgress] 可选，用于报告进度。
///
/// 返回 [SplitResult]：成功时包含输出文件路径列表，失败时包含 [errorMessage]。
/// 实现采用原始字节流按行（\n 为界）读写，不做字符解码，支持任意编码（UTF-8/GBK/Latin-1 等）及含非 UTF-8 的日志。
Future<SplitResult> splitLogFile({
  required String inputPath,
  required SplitMode mode,
  required int value,
  String? outputDir,
  SplitProgressCallback? onProgress,
}) async {
  final file = File(inputPath);
  if (!await file.exists()) {
    return SplitResult(success: false, errorMessage: '文件不存在: $inputPath');
  }

  final totalBytes = await file.length();
  final outDir = outputDir ?? p.dirname(inputPath);
  if (outputDir != null) {
    await Directory(outDir).create(recursive: true);
  }
  final baseName = p.basenameWithoutExtension(inputPath);
  final ext = p.extension(inputPath);

  try {
    final outputPaths = <String>[];
    var partIndex = 0;
    var bytesRead = 0;
    var linesReadTotal = 0;
    IOSink? currentSink;
    var currentPartBytes = 0;
    var linesInPart = 0;
    final maxBytesPerPart = mode == SplitMode.bySizeMb ? value * 1024 * 1024 : null;
    final maxLinesPerPart = mode == SplitMode.byLines ? value : null;

    IOSink openNextPart() {
      partIndex++;
      final path = p.join(outDir, '$baseName.part$partIndex$ext');
      outputPaths.add(path);
      return File(path).openWrite();
    }

    Future<void> closeCurrent(IOSink? sink) async {
      if (sink == null) return;
      await sink.flush();
      await sink.close();
    }

    currentSink = openNextPart();

    // 原始字节流，按 \n 切行，不做 UTF-8 解码，避免 FormatException（支持 GBK 等任意编码）
    final newline = 0x0A;
    List<int> lineBuffer = [];

    await for (final chunk in file.openRead()) {
      bytesRead += chunk.length;
      var start = 0;
      for (var i = 0; i < chunk.length; i++) {
        if (chunk[i] == newline) {
          lineBuffer.addAll(chunk.sublist(start, i + 1));
          final lineBytes = lineBuffer.length;
          linesReadTotal++;

          final overSize = maxBytesPerPart != null && (currentPartBytes + lineBytes) > maxBytesPerPart;
          final overLines = maxLinesPerPart != null && (linesInPart + 1) > maxLinesPerPart;
          if (partIndex > 0 && (overSize || overLines)) {
            await closeCurrent(currentSink);
            currentSink = openNextPart();
            currentPartBytes = 0;
            linesInPart = 0;
          }

          currentSink!.add(lineBuffer);
          currentPartBytes += lineBytes;
          linesInPart++;
          lineBuffer = [];
          start = i + 1;
        }
      }
      if (start < chunk.length) {
        lineBuffer.addAll(chunk.sublist(start));
      }
      onProgress?.call(bytesRead, totalBytes, partIndex);
    }

    // 末尾无 \n 的剩余内容当作最后一行写入
    if (lineBuffer.isNotEmpty) {
      linesReadTotal++;
      currentSink!.add(lineBuffer);
    }

    await closeCurrent(currentSink);
    return SplitResult(
      success: true,
      outputPaths: outputPaths,
      bytesRead: bytesRead,
      linesRead: linesReadTotal,
    );
  } catch (e, st) {
    return SplitResult(
      success: false,
      errorMessage: '$e\n$st',
    );
  }
}
