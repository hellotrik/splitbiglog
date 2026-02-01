import 'dart:convert';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart';

/// ServerTc.cfg DataPwd 加解密服务
///
/// 职责：按 doc/数据库密码加解密算法.md 规范，对 DataPwd 字段做 AES-256-CBC 加密/解密，
/// 与既有 C# 上位机及配置文件完全兼容。
/// 设计：Key 由密钥字符串（可从界面设置）右填充空格至 32 字符再 UTF-8 取前 32 字节；
/// IV 由历史 16 字节经 UTF-8 解码（非法字节→U+FFFD）再编码、右填充空格至 16 字节取前 16。
/// 算法：AES/CBC/PKCS7，密文 Base64 输出。
const String defaultDataPwdKeyStr = 'cy626324184';

const List<int> _aesIvRaw = [
  0x12, 0x34, 0x56, 0x78, 0x90, 0xAB, 0xCD, 0xEF,
  0x12, 0x34, 0x56, 0x78, 0x90, 0xAB, 0xCD, 0xEF,
];

/// 密钥字节：Key 字符串右填充空格至 32，UTF-8 编码取前 32 字节。[keyStr] 为空时使用 [defaultDataPwdKeyStr]。
List<int> getDataPwdKeyBytes(String keyStr) {
  final s = (keyStr.isEmpty ? defaultDataPwdKeyStr : keyStr).padRight(32);
  final b = utf8.encode(s);
  return b.length >= 32 ? b.sublist(0, 32) : [...b, ...List.filled(32 - b.length, 0x20)];
}

/// IV 字节：历史 AesIv 16 字节 → UTF-8 解码（非法→U+FFFD）→ UTF-8 编码 → 右填充空格至 16 取前 16
List<int> getDataPwdIvBytes() {
  final vectorString = utf8.decode(_aesIvRaw, allowMalformed: true);
  List<int> vectorBytes = utf8.encode(vectorString);
  if (vectorBytes.length < 16) {
    vectorBytes = [...vectorBytes, ...List.filled(16 - vectorBytes.length, 0x20)];
  }
  return vectorBytes.sublist(0, 16);
}

/// 加密：明文 UTF-8 → AES-256-CBC 加密 → Base64
/// [keyStr] 密钥字符串，空则用 [defaultDataPwdKeyStr]。返回 Base64 字符串；异常返回 null。
String? encryptDataPwd(String plainText, {String keyStr = defaultDataPwdKeyStr}) {
  try {
    final key = Key(Uint8List.fromList(getDataPwdKeyBytes(keyStr)));
    final iv = IV(Uint8List.fromList(getDataPwdIvBytes()));
    final encrypter = Encrypter(AES(key, mode: AESMode.cbc));
    final encrypted = encrypter.encrypt(plainText, iv: iv);
    return encrypted.base64;
  } catch (e) {
    return null;
  }
}

/// 解密：Base64 字符串 → 解码得密文 → AES-256-CBC 解密 → UTF-8 明文
/// [keyStr] 密钥字符串，空则用 [defaultDataPwdKeyStr]。成功返回明文，失败返回 null。
String? decryptDataPwd(String base64Cipher, {String keyStr = defaultDataPwdKeyStr}) {
  try {
    final key = Key(Uint8List.fromList(getDataPwdKeyBytes(keyStr)));
    final iv = IV(Uint8List.fromList(getDataPwdIvBytes()));
    final encrypter = Encrypter(AES(key, mode: AESMode.cbc));
    final decrypted = encrypter.decrypt(Encrypted.fromBase64(base64Cipher.trim()), iv: iv);
    return decrypted;
  } catch (_) {
    return null;
  }
}
