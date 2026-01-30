import 'package:path/path.dart' as p;

/// 上次选择文件/目录时使用的文件夹路径，供下次打开选择对话框时作为初始目录，避免每次都从根目录找起。
String? lastDirectoryForFilePick;

/// 选择文件后更新记忆目录（使用该文件所在目录）
void updateLastDirectoryFromFile(String filePath) {
  lastDirectoryForFilePick = p.dirname(filePath);
}

/// 选择目录后更新记忆目录
void updateLastDirectoryFromDir(String dirPath) {
  lastDirectoryForFilePick = dirPath;
}
