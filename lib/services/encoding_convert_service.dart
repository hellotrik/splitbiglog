import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:enough_convert/gbk.dart';
import 'package:path/path.dart' as p;

/// 单次编码转换的结果摘要
class EncodingConvertResult {
  const EncodingConvertResult({
    required this.success,
    this.outputPath,
    this.errorMessage,
    this.bytesRead,
    this.bytesWritten,
  });

  final bool success;
  final String? outputPath;
  final String? errorMessage;
  final int? bytesRead;
  final int? bytesWritten;
}

/// 转换进度回调：已读字节、总字节（可选）、已写字节
typedef EncodingConvertProgressCallback = void Function(
  int bytesRead,
  int? totalBytes,
  int bytesWritten,
);

/// 批量转换结果：成功数、失败数、输出路径列表、失败项（输入路径 + 错误信息）
class BatchConvertResult {
  const BatchConvertResult({
    required this.successCount,
    required this.failCount,
    this.outputPaths = const [],
    this.failures = const [],
  });

  final int successCount;
  final int failCount;
  final List<String> outputPaths;
  final List<({String inputPath, String errorMessage})> failures;
}

/// 根据公式生成输出文件名。[formula] 中 {name} 替换为不含扩展名的原名，{ext} 替换为扩展名（含点，如 .log）。
/// 默认公式为 "{name}.converted{ext}"。
String formatOutputFileName(String baseNameWithoutExt, String extension, String formula) {
  final ext = extension.startsWith('.') ? extension : '.$extension';
  return formula
      .replaceAll(RegExp(r'\{name\}', caseSensitive: false), baseNameWithoutExt)
      .replaceAll(RegExp(r'\{ext\}', caseSensitive: false), ext);
}

/// 预览结果：原编码预览文本、目标编码预览文本、取样字节数、目标取样字节数
class EncodingPreviewResult {
  const EncodingPreviewResult({
    required this.sourcePreview,
    required this.targetPreview,
    required this.sampleBytes,
    this.targetSampleBytes,
    this.previewError,
  });

  final String sourcePreview;
  final String targetPreview;
  final int sampleBytes;
  final int? targetSampleBytes;
  final String? previewError;
}

/// 支持的编码条目：内部名、显示名、解码/编码、多字节最大字节数（用于流式边界）
class _EncodingEntry {
  const _EncodingEntry({
    required this.name,
    required this.displayName,
    required this.decodeBytes,
    required this.encodeString,
    this.maxBytesPerChar = 1,
  });

  final String name;
  final String displayName;
  final String Function(List<int> bytes) decodeBytes;
  final List<int> Function(String s) encodeString;
  final int maxBytesPerChar;
}

/// 文本编码转换服务
///
/// 职责：对大文件或分割后的文件做原编码→目标编码的流式转换，支持预览。
/// 设计：使用字节流分块读取，按编码的 maxBytesPerChar 做边界缓冲，避免多字节字符被截断；
/// UTF-8/Latin-1/ASCII 使用 dart:convert，GBK 使用 enough_convert，保证桌面端一致行为。
/// 大文件通过 onProgress 报告进度，不一次性读入内存。
List<_EncodingEntry> _getEncodingEntries() {
  const utf8 = _EncodingEntry(
    name: 'utf-8',
    displayName: 'UTF-8',
    decodeBytes: _decodeUtf8,
    encodeString: _encodeUtf8,
    maxBytesPerChar: 4,
  );
  const gbk = _EncodingEntry(
    name: 'gbk',
    displayName: 'GBK / GB2312',
    decodeBytes: _decodeGbk,
    encodeString: _encodeGbk,
    maxBytesPerChar: 2,
  );
  const latin1 = _EncodingEntry(
    name: 'iso-8859-1',
    displayName: 'ISO-8859-1 (Latin-1)',
    decodeBytes: _decodeLatin1,
    encodeString: _encodeLatin1,
    maxBytesPerChar: 1,
  );
  const ascii = _EncodingEntry(
    name: 'ascii',
    displayName: 'ASCII',
    decodeBytes: _decodeAscii,
    encodeString: _encodeAscii,
    maxBytesPerChar: 1,
  );
  return [utf8, gbk, latin1, ascii];
}

String _decodeUtf8(List<int> bytes) =>
    utf8.decode(bytes, allowMalformed: true);
List<int> _encodeUtf8(String s) => utf8.encode(s);

String _decodeGbk(List<int> bytes) => const GbkCodec().decode(bytes);
List<int> _encodeGbk(String s) => const GbkCodec().encode(s);

String _decodeLatin1(List<int> bytes) => latin1.decode(bytes);
List<int> _encodeLatin1(String s) => latin1.encode(s);

String _decodeAscii(List<int> bytes) => ascii.decode(bytes, allowInvalid: true);
List<int> _encodeAscii(String s) => ascii.encode(s);

/// 返回支持的编码显示名列表（与 name 一一对应，用于下拉）
List<String> getSupportedEncodingDisplayNames() =>
    _getEncodingEntries().map((e) => e.displayName).toList();

/// 根据显示名取内部名
String getEncodingNameByDisplayName(String displayName) {
  final entry = _getEncodingEntries().firstWhere(
    (e) => e.displayName == displayName,
    orElse: () => _getEncodingEntries().first,
  );
  return entry.name;
}

/// 根据内部名取编码条目
_EncodingEntry _getEntryByName(String name) {
  return _getEncodingEntries().firstWhere(
    (e) => e.name == name,
    orElse: () => _getEncodingEntries().first,
  );
}

/// 预览转换：读取文件前 [maxSampleBytes] 字节，用原编码解码并截取前若干字符，再编码到目标编码得到预览与字节数。
/// 用于用户在确认前查看原内容与目标编码下的效果。
Future<EncodingPreviewResult> previewEncodingConversion({
  required String filePath,
  required String sourceEncodingName,
  required String targetEncodingName,
  int maxSampleBytes = 8192,
  int maxPreviewChars = 500,
}) async {
  final file = File(filePath);
  if (!await file.exists()) {
    return EncodingPreviewResult(
      sourcePreview: '',
      targetPreview: '',
      sampleBytes: 0,
      previewError: '文件不存在: $filePath',
    );
  }
  try {
    final list = <int>[];
    await for (final chunk in file.openRead()) {
      list.addAll(chunk);
      if (list.length >= maxSampleBytes) break;
    }
    final bytes = list.length > maxSampleBytes
        ? list.sublist(0, maxSampleBytes)
        : list;
    if (bytes.isEmpty) {
      return const EncodingPreviewResult(
        sourcePreview: '(空文件)',
        targetPreview: '(空文件)',
        sampleBytes: 0,
      );
    }
    final sourceEntry = _getEntryByName(sourceEncodingName);
    final targetEntry = _getEntryByName(targetEncodingName);
    String sourceText;
    try {
      sourceText = sourceEntry.decodeBytes(bytes);
    } catch (e) {
      return EncodingPreviewResult(
        sourcePreview: '',
        targetPreview: '',
        sampleBytes: bytes.length,
        previewError: '原编码解码失败: $e',
      );
    }
    final sourcePreview = sourceText.length > maxPreviewChars
        ? '${sourceText.substring(0, maxPreviewChars)}…'
        : sourceText;
    final targetBytes = targetEntry.encodeString(sourceText);
    const maxPreviewBytes = 600;
    final targetPreviewBytes = targetBytes.length > maxPreviewBytes
        ? targetBytes.sublist(0, maxPreviewBytes)
        : targetBytes;
    String targetPreviewText;
    try {
      targetPreviewText = targetEntry.decodeBytes(targetPreviewBytes);
    } catch (_) {
      targetPreviewText = '[目标编码下前 ${targetPreviewBytes.length} 字节]';
    }
    if (targetBytes.length > maxPreviewBytes) {
      targetPreviewText = '$targetPreviewText…';
    }
    return EncodingPreviewResult(
      sourcePreview: sourcePreview,
      targetPreview: targetPreviewText,
      sampleBytes: bytes.length,
      targetSampleBytes: targetBytes.length,
    );
  } catch (e) {
    return EncodingPreviewResult(
      sourcePreview: '',
      targetPreview: '',
      sampleBytes: 0,
      previewError: '$e',
    );
  }
}

/// 将 [inputPath] 从原编码 [sourceEncodingName] 转为目标编码 [targetEncodingName]，写入 [outputPath]。
/// [outputPath] 为空时先写临时文件，再删除原文件并重命名，即覆盖原文件。
/// 大文件采用分块读取、按多字节边界缓冲，避免截断字符；[onProgress] 报告已读/总/已写。
Future<EncodingConvertResult> convertFileEncoding({
  required String inputPath,
  required String sourceEncodingName,
  required String targetEncodingName,
  String? outputPath,
  EncodingConvertProgressCallback? onProgress,
}) async {
  final file = File(inputPath);
  if (!await file.exists()) {
    return EncodingConvertResult(
      success: false,
      errorMessage: '文件不存在: $inputPath',
    );
  }
  final totalBytes = await file.length();
  final bool outputSameAsInput = outputPath != null &&
      outputPath.isNotEmpty &&
      p.normalize(p.absolute(outputPath)) == p.normalize(p.absolute(inputPath));
  final bool overwriteOriginal =
      outputPath == null || outputPath.isEmpty || outputSameAsInput;
  final String outPath;
  if (overwriteOriginal) {
    outPath = p.join(
      p.dirname(inputPath),
      '${p.basename(inputPath)}.converted.tmp',
    );
  } else {
    outPath = outputPath;
  }
  final sourceEntry = _getEntryByName(sourceEncodingName);
  final targetEntry = _getEntryByName(targetEncodingName);
  final carrySize = sourceEntry.maxBytesPerChar;
  try {
    // 先 await 打开输出文件，使 PathAccessException 在本次 try 内抛出并被捕获（openWrite 的打开是异步的会漏掉）
    final outFile = await File(outPath).open(mode: FileMode.write);
    int bytesRead = 0;
    int bytesWritten = 0;
    try {
      List<int> carry = [];
      await for (final chunk in file.openRead()) {
        final withCarry = [...carry, ...chunk];
        int decodeEnd = withCarry.length - carrySize;
        if (decodeEnd <= 0) {
          carry = withCarry;
          bytesRead += chunk.length;
          onProgress?.call(bytesRead, totalBytes, bytesWritten);
          continue;
        }
        // 多字节编码（如 GBK）可能在边界处截断字符，导致 FormatException；解码失败则少解一字节并入 carry 重试
        String decoded;
        while (true) {
          final toDecode = withCarry.sublist(0, decodeEnd);
          try {
            decoded = sourceEntry.decodeBytes(toDecode);
            break;
          } catch (e) {
            if ((e is FormatException || e is Exception) && decodeEnd > 0) {
              decodeEnd--;
            } else {
              rethrow;
            }
          }
        }
        carry = withCarry.sublist(decodeEnd);
        bytesRead += chunk.length;
        final encoded = targetEntry.encodeString(decoded);
        await outFile.writeFrom(encoded);
        bytesWritten += encoded.length;
        onProgress?.call(bytesRead, totalBytes, bytesWritten);
      }
      if (carry.isNotEmpty) {
        final decoded = sourceEntry.decodeBytes(carry);
        final encoded = targetEntry.encodeString(decoded);
        await outFile.writeFrom(encoded);
        bytesWritten += encoded.length;
      }
    } finally {
      await outFile.close();
    }
    if (overwriteOriginal) {
      await File(inputPath).delete();
      await File(outPath).rename(inputPath);
      return EncodingConvertResult(
        success: true,
        outputPath: inputPath,
        bytesRead: bytesRead,
        bytesWritten: bytesWritten,
      );
    }
    return EncodingConvertResult(
      success: true,
      outputPath: outPath,
      bytesRead: bytesRead,
      bytesWritten: bytesWritten,
    );
  } on PathAccessException catch (_) {
    return EncodingConvertResult(
      success: false,
      errorMessage: '覆盖原文件需要该目录的写入权限。请点击「选择保存位置」，在弹窗里选到原文件所在文件夹、文件名填原文件名（如 xxx.log），点保存后再点「确认转换」即可覆盖。',
    );
  } on FileSystemException catch (e) {
    if (e.osError?.errorCode == 1) {
      return EncodingConvertResult(
        success: false,
        errorMessage: '覆盖原文件需要该目录的写入权限。请点击「选择保存位置」，在弹窗里选到原文件所在文件夹、文件名填原文件名（如 xxx.log），点保存后再点「确认转换」即可覆盖。',
      );
    }
    return EncodingConvertResult(
      success: false,
      errorMessage: '${e.message}${e.osError != null ? " (errno ${e.osError!.errorCode})" : ""}',
    );
  } catch (e, st) {
    return EncodingConvertResult(
      success: false,
      errorMessage: '$e\n$st',
    );
  }
}
