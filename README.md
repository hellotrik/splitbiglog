# 大日志切割 (SplitBiglog)

Flutter 桌面应用，用于将大型日志文件按大小或行数切割成多个小文件，采用流式读写，不将整个文件载入内存。

## 功能

- **按大小切割**：指定每片最大 MB 数，按字节边界在行尾切分
- **按行数切割**：指定每片最大行数
- 选择本地日志文件 → 设置切割方式与参数 → 开始切割 → 查看进度与生成的分片列表

## 运行

```bash
# 安装依赖
flutter pub get

# 桌面运行（当前平台）
flutter run -d windows   # Windows
flutter run -d macos     # macOS
flutter run -d linux     # Linux
```

## 输出

分片文件与源文件同目录，命名格式：`原文件名.part1.log`、`原文件名.part2.log` …

## 技术说明

- 使用 `dart:io` 流式读取 + `utf8.decoder` + `LineSplitter` 按行处理，内存占用与单行长度相关，不随文件总大小增长
- 桌面选文件使用 `file_picker`，支持 Windows / macOS / Linux
