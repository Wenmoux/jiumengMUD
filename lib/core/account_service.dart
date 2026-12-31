// [INPUT]: ZJ 账号中心 HTTP 接口、摘要算法与服务器返回的区服名册。
// [OUTPUT]: 账号注册、账号名册登录、分页和 HTTP challenge 校验。
// [POS]: 登录层唯一账号网络边界，不将账号密码传入协议解析日志。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'models.dart';

class AccountService {
  AccountService({this.baseUrl = defaultBaseUrl});

  static const defaultBaseUrl = 'http://106.52.84.40:8081';
  static const _salt = 'AP4s3dF5';
  final String baseUrl;

  Future<List<Realm>> login(String account, String password) async {
    _validateCredentials(account, password);
    final response = await _request(_realmListUri(account, password, 1));
    if (response.statusCode != 200) throw const AccountException('账号服务暂不可用');
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body.length > 20000 ||
        RegExp(
          r'<html|<script|fatal error|warning:',
          caseSensitive: false,
        ).hasMatch(body)) {
      throw const AccountException('账号服务返回异常');
    }
    if (!body.startsWith(r'$l#')) {
      throw AccountException(
        body.isEmpty
            ? '账号或密码不正确'
            : body.substring(0, body.length.clamp(0, 200)),
      );
    }
    final realms = parseRealmPage(body, trailingEmail: true);
    if (realms.isEmpty) throw const AccountException('账号名录没有有效区服');
    return realms;
  }

  Future<List<Realm>> getRealmPage(
    String account,
    String password,
    int page,
  ) async {
    if (page < 1) throw const AccountException('页码无效');
    _validateCredentials(account, password);
    final response = await _request(_realmListUri(account, password, page));
    if (response.statusCode != 200) throw const AccountException('区服名录暂不可用');
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body.length > 20000) throw const AccountException('区服名录响应过大');
    if (body.contains('最后一页')) throw AccountException(body);
    final realms = parseRealmPage(body, trailingEmail: true);
    if (realms.isEmpty) {
      throw AccountException(body.isEmpty ? '区服名录格式错误' : body);
    }
    return realms;
  }

  Future<String> verifyRealm(
    Realm realm,
    String account,
    String password,
    String challenge,
  ) async {
    _validateCredentials(account, password);
    if (challenge.isEmpty ||
        challenge.length > 256 ||
        RegExp(r'[\r\n\x00]').hasMatch(challenge)) {
      throw const AccountException('区服校验串无效');
    }
    final query = Uri.parse('$baseUrl/mobistj/check.php').replace(
      queryParameters: {
        'ip': realm.host,
        'port': '${realm.port}',
        'key': '$challenge$_salt',
      },
    );
    final response = await _request(query);
    if (response.statusCode != 200) throw const AccountException('区服验证服务暂不可用');
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body.length > 512 || body.contains('<')) {
      throw const AccountException('区服验证响应无效');
    }
    if (body.isEmpty ||
        body == '0' ||
        body.contains('客户端非法') ||
        body.toLowerCase().contains('error')) {
      throw const AccountException('服务器拒绝该校验串');
    }
    return body;
  }

  Future<void> register({
    required String account,
    required String password,
    required String phone,
    required String email,
  }) async {
    _validateCredentials(account, password);
    if (password.length < 6 ||
        password.length > 15 ||
        !RegExp(r'^\d{11}$').hasMatch(phone) ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      throw const AccountException('请检查账号、密码、手机号和邮箱');
    }
    final query = Uri.parse('$baseUrl/mobistj/reg.php').replace(
      queryParameters: {
        'id': account,
        'pass': password,
        'phone': phone,
        'email': email,
        'key': md5Text('$account$password$phone$_salt'),
      },
    );
    final response = await _request(query);
    if (response.statusCode != 200) throw const AccountException('注册服务暂不可用');
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (body == '注册成功') return;
    if (body.isEmpty ||
        body.length > 200 ||
        body.contains('<') ||
        [password, phone, email].any(body.contains)) {
      throw const AccountException('注册失败，请检查资料或稍后重试');
    }
    throw AccountException(body);
  }

  static String md5Text(String value) {
    final bytes = value.codeUnits
        .map((unit) => unit & 0xff)
        .toList(growable: false);
    return md5.convert(bytes).toString();
  }

  Uri _realmListUri(String account, String password, int page) =>
      Uri.parse('$baseUrl/mobistj/loginto.php').replace(
        queryParameters: {
          'id': account,
          'pass': password,
          'key': md5Text('$account$password$_salt'),
          'page': '$page',
        },
      );

  static void _validateCredentials(String account, String password) {
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9]{3,11}$').hasMatch(account) ||
        password.isEmpty ||
        password.length > 64 ||
        RegExp(r'[║\r\n\x00]').hasMatch(password)) {
      throw const AccountException('请填写有效的账号和密码');
    }
  }

  Future<_HttpResponse> _request(
    Uri uri, {
    String method = 'GET',
    Map<String, String>? form,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request =
          await (method == 'POST' ? client.postUrl(uri) : client.getUrl(uri))
              .timeout(const Duration(seconds: 10));
      request.followRedirects = false;
      if (form != null) {
        request.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
          charset: 'utf-8',
        );
        request.write(Uri(queryParameters: form).query);
      }
      return await _read(request);
    } finally {
      client.close(force: true);
    }
  }

  static Future<_HttpResponse> _read(HttpClientRequest request) async {
    final response = await request.close().timeout(const Duration(seconds: 15));
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > 25000) {
        throw const AccountException('账号服务响应过大');
      }
      bytes.addAll(chunk);
    }
    return _HttpResponse(response.statusCode, bytes);
  }
}

class AccountException implements Exception {
  const AccountException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _HttpResponse {
  const _HttpResponse(this.statusCode, this.bodyBytes);
  final int statusCode;
  final List<int> bodyBytes;
}
