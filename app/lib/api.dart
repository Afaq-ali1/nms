import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final String message;
  final int? status;
  ApiException(this.message, [this.status]);
  @override
  String toString() => message;
}

/// Talks to server.py over the VPN. Keeps the login token on the phone.
class Api {
  Api._();
  static final Api instance = Api._();

  String? baseUrl;
  String? token;
  String? userName;

  bool get loggedIn => baseUrl != null && token != null;

  // Settings are kept in a small JSON file in the app's private folder.
  // (No plugins needed, so the app builds without Windows Developer Mode.)
  File get _file => File('${Directory.systemTemp.path}${Platform.pathSeparator}kkn_optics.json');

  Map<String, dynamic> _read() {
    try {
      return jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  void _save() {
    try {
      _file.writeAsStringSync(jsonEncode(
          {'baseUrl': baseUrl, 'token': token, 'userName': userName}));
    } catch (_) {}
  }

  Future<void> load() async {
    final j = _read();
    baseUrl = j['baseUrl'] as String?;
    token = j['token'] as String?;
    userName = j['userName'] as String?;
  }

  static String normalizeUrl(String url) {
    url = url.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    return url;
  }

  Future<void> login(String url, String user, String pass) async {
    url = normalizeUrl(url);
    final r = await http
        .post(Uri.parse('$url/api/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'username': user.trim(), 'password': pass}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw ApiException(_error(r), r.statusCode);
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    baseUrl = url;
    token = j['token'] as String;
    userName = (j['name'] as String?) ?? user;
    _save();
  }

  /// Forget the session but keep the server URL for next login.
  Future<void> logout() async {
    token = null;
    _save();
  }

  Future<dynamic> get(String path, [Map<String, String>? query]) async {
    if (!loggedIn) throw ApiException('Please log in', 401);
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final r = await http
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 60));
    if (r.statusCode == 401) {
      await logout();
      throw ApiException(_error(r), 401);
    }
    if (r.statusCode != 200) throw ApiException(_error(r), r.statusCode);
    return jsonDecode(r.body);
  }

  String _error(http.Response r) {
    try {
      final d = (jsonDecode(r.body) as Map<String, dynamic>)['detail'];
      if (d is String) return d;
    } catch (_) {}
    return 'Server error ${r.statusCode}';
  }
}

String friendlyError(Object e) {
  if (e is ApiException) return e.message;
  if (e is TimeoutException) {
    return 'Server did not respond. Check that the VPN is connected.';
  }
  if (e is SocketException || e is http.ClientException) {
    return 'Cannot reach the server. Is the VPN connected?';
  }
  if (e is FormatException) return 'Bad server address or response.';
  return e.toString();
}
