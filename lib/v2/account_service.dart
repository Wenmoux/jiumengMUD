/*
 * [INPUT]: 旧梦账号中心 HTTP 接口、账号凭据与区服名册响应。
 * [OUTPUT]: 账号登录、注册、区服分页和区服名册解析。
 * [POS]: V2 入口层唯一的账号中心网络边界，不参与游戏协议解析。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class MudAccountService {
  MudAccountService({this.baseUrl = defaultBaseUrl});

  static const defaultBaseUrl = 'http://106.52.84.40:8081';
  static const _salt = 'AP4s3dF5';

  final String baseUrl;

  Future<List<MudRealmDirectoryEntry>> login(
    String account,
    String passcode,
  ) async {
    _validateCredentials(account, passcode);
    final response = await _request(_realmListUri(account, passcode, 1));
    if (response.statusCode != 200) {
      throw const MudAccountException('账号服务暂不可用');
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body.length > 20000 ||
        RegExp(
          r'<html|<script|fatal error|warning:',
          caseSensitive: false,
        ).hasMatch(body)) {
      throw const MudAccountException('账号服务返回异常');
    }
    if (!body.startsWith(r'$l#')) {
      throw MudAccountException(
        body.isEmpty
            ? '账号或密码不正确'
            : body.substring(0, body.length.clamp(0, 200)),
      );
    }
    final realms = parseMudRealmPage(body, trailingEmail: true);
    if (realms.isEmpty) {
      throw const MudAccountException('账号名录没有有效区服');
    }
    return realms;
  }

  Future<List<MudRealmDirectoryEntry>> page(
    String account,
    String passcode,
    int page,
  ) async {
    if (page < 1) throw const MudAccountException('页码无效');
    _validateCredentials(account, passcode);
    final response = await _request(_realmListUri(account, passcode, page));
    if (response.statusCode != 200) {
      throw const MudAccountException('区服名录暂不可用');
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body.length > 20000) {
      throw const MudAccountException('区服名录响应过大');
    }
    if (body.contains('最后一页')) throw MudAccountException(body);
    final realms = parseMudRealmPage(body, trailingEmail: true);
    if (realms.isEmpty) {
      throw MudAccountException(body.isEmpty ? '区服名录格式错误' : body);
    }
    return realms;
  }

  Future<void> register({
    required String account,
    required String passcode,
    required String phone,
    required String email,
  }) async {
    _validateCredentials(account, passcode);
    if (passcode.length < 6 ||
        passcode.length > 15 ||
        !RegExp(r'^\d{11}$').hasMatch(phone) ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      throw const MudAccountException('请检查账号、密码、手机号和邮箱');
    }
    final response = await _request(
      Uri.parse('$baseUrl/mobistj/reg.php').replace(
        queryParameters: {
          'id': account,
          'pass': passcode,
          'phone': phone,
          'email': email,
          'key': md5Text('$account$passcode$phone$_salt'),
        },
      ),
    );
    if (response.statusCode != 200) {
      throw const MudAccountException('注册服务暂不可用');
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body == '注册成功') return;
    if (body.isEmpty ||
        body.length > 200 ||
        body.contains('<') ||
        [passcode, phone, email].any(body.contains)) {
      throw const MudAccountException('注册失败，请检查资料或稍后重试');
    }
    throw MudAccountException(body);
  }

  Future<String> verifyRealm({
    required String host,
    required int port,
    required String challenge,
  }) async {
    if (host.trim().isEmpty || port < 1 || port > 65535) {
      throw const MudAccountException('区服地址无效');
    }
    if (challenge.isEmpty ||
        challenge.length > 256 ||
        RegExp(r'[\r\n\x00]').hasMatch(challenge)) {
      throw const MudAccountException('区服校验串无效');
    }
    final response = await _request(
      Uri.parse('$baseUrl/mobistj/check.php').replace(
        queryParameters: {
          'ip': host,
          'port': '$port',
          'key': '$challenge$_salt',
        },
      ),
    );
    if (response.statusCode != 200) {
      throw const MudAccountException('区服验证服务暂不可用');
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body.length > 512 || body.contains('<')) {
      throw const MudAccountException('区服验证响应无效');
    }
    if (body.isEmpty ||
        body == '0' ||
        body.contains('客户端非法') ||
        body.toLowerCase().contains('error')) {
      throw const MudAccountException('服务器拒绝该校验串');
    }
    return body;
  }

  static String md5Text(String value) {
    final bytes = value.codeUnits.map((unit) => unit & 0xff).toList();
    return md5.convert(bytes).toString();
  }

  Uri _realmListUri(String account, String passcode, int page) =>
      Uri.parse('$baseUrl/mobistj/loginto.php').replace(
        queryParameters: {
          'id': account,
          'pass': passcode,
          'key': md5Text('$account$passcode$_salt'),
          'page': '$page',
        },
      );

  static void _validateCredentials(String account, String passcode) {
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9]{3,11}$').hasMatch(account) ||
        passcode.isEmpty ||
        passcode.length > 64 ||
        RegExp(r'[║\r\n\x00]').hasMatch(passcode)) {
      throw const MudAccountException('请填写有效的账号和密码');
    }
  }

  Future<_MudHttpResponse> _request(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.followRedirects = false;
      return await _read(request);
    } finally {
      client.close(force: true);
    }
  }

  static Future<_MudHttpResponse> _read(HttpClientRequest request) async {
    final response = await request.close().timeout(const Duration(seconds: 15));
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > 25000) {
        throw const MudAccountException('账号服务响应过大');
      }
      bytes.addAll(chunk);
    }
    return _MudHttpResponse(response.statusCode, bytes);
  }
}

class MudAccountException implements Exception {
  const MudAccountException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MudRealmDirectoryEntry {
  const MudRealmDirectoryEntry({
    required this.raw,
    required this.name,
    required this.host,
    required this.port,
    this.key = '',
    this.accountEmail,
  });

  final String raw;
  final String name;
  final String host;
  final int port;
  final String key;
  final String? accountEmail;

  String get displayName => raw.split('&').first.trim();
}

List<MudRealmDirectoryEntry> parseMudRealmPage(
  String input, {
  bool trailingEmail = false,
}) {
  if (!input.startsWith(r'$l#')) return const [];
  final entries = input.substring(3).trim().split('|');
  if (entries.length < 2) return const [];
  final realmEntries = trailingEmail
      ? entries.take(entries.length - 1)
      : entries;
  final email = trailingEmail ? entries.last.trim() : null;
  final realms = <MudRealmDirectoryEntry>[];
  for (final raw in realmEntries) {
    final fields = raw.split('&');
    if (fields.length < 3) continue;
    final name = fields[0].trim();
    final host = fields[1].trim();
    final port = int.tryParse(fields[2].trim());
    if (name.isEmpty ||
        host.isEmpty ||
        host.contains(RegExp(r'[\s/\x00]')) ||
        port == null ||
        port < 1 ||
        port > 65535) {
      continue;
    }
    realms.add(
      MudRealmDirectoryEntry(
        raw: raw,
        name: name.replaceFirst(
          RegExp(r'^(?:第)?[一二三四五六七八九十百零〇两0-9]+区[ ·•・.、:：_—-]*'),
          '',
        ),
        host: host,
        port: port,
        key: fields.length > 5 ? fields[5] : '',
        accountEmail: email,
      ),
    );
  }
  return List.unmodifiable(realms);
}

class _MudHttpResponse {
  const _MudHttpResponse(this.statusCode, this.bodyBytes);

  final int statusCode;
  final List<int> bodyBytes;
}
