import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_environment.dart';
import 'compression/gzip_body.dart';
import 'token_store.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.offline = false});
  final String message;
  final int? statusCode;
  final bool offline;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Set once any response says the server accepts gzip request bodies
  /// (`X-Accept-Request-Encoding`). Until then uploads go uncompressed, so
  /// an older server never receives a body it can't read.
  static bool serverAcceptsGzip = false;

  /// Bodies smaller than this aren't worth compressing.
  static const _compressMinBytes = 1024;

  Future<http.Response> get(String path) => _send('GET', path);

  /// [compress] gzips large bodies when the server supports it (sync uploads).
  Future<http.Response> post(
    String path, [
    Map<String, dynamic>? body,
    bool compress = false,
  ]) =>
      _send('POST', path, body, false, compress);

  Future<http.Response> put(String path, [Map<String, dynamic>? body]) =>
      _send('PUT', path, body);

  Future<http.Response> delete(String path, [Map<String, dynamic>? body]) =>
      _send('DELETE', path, body);

  Future<http.Response> _send(
    String method,
    String path, [
    Map<String, dynamic>? body,
    bool retried = false,
    bool compress = false,
  ]) async {
    final uri = Uri.parse('${AppEnvironment.apiBaseUrl}$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    final token = await TokenStore.accessToken();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final encoded = body == null ? null : jsonEncode(body);
    Object? payload = encoded;
    var payloadBytes = encoded?.length ?? 0;
    if (compress && serverAcceptsGzip && encoded != null) {
      final raw = utf8.encode(encoded);
      if (raw.length >= _compressMinBytes) {
        final zipped = gzipBody(raw);
        if (zipped != null && zipped.length < raw.length) {
          headers['Content-Encoding'] = 'gzip';
          payload = zipped;
          payloadBytes = zipped.length;
        }
      }
    }
    try {
      late final Future<http.Response> request;
      switch (method) {
        case 'GET':
          request = _http.get(uri, headers: headers);
          break;
        case 'PUT':
          request = _http.put(uri, headers: headers, body: payload);
          break;
        case 'DELETE':
          request = _http.delete(uri, headers: headers, body: payload);
          break;
        default:
          request = _http.post(uri, headers: headers, body: payload);
      }
      final response = await request.timeout(_timeoutFor(payloadBytes));
      final accepts = response.headers['x-accept-request-encoding'];
      if (accepts != null && accepts.contains('gzip')) {
        serverAcceptsGzip = true;
      }

      if (response.statusCode == 401 &&
          !retried &&
          !path.startsWith('/api/auth/')) {
        final refreshed = await _refresh();
        if (refreshed) {
          return _send(method, path, body, true, compress);
        }
      }
      return response;
    } on TimeoutException {
      throw ApiException('Server timed out', offline: true);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('No connection to server', offline: true);
    }
  }

  Future<bool> _refresh() async {
    final refresh = await TokenStore.refreshToken();
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final uri = Uri.parse('${AppEnvironment.apiBaseUrl}/api/auth/refresh');
      final response = await _http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': refresh}),
          )
          .timeout(AppEnvironment.apiTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      final data = jsonDecode(response.body);
      if (data is! Map) return false;
      await TokenStore.save(
        accessToken: data['accessToken']?.toString() ?? '',
        refreshToken: data['refreshToken']?.toString() ?? refresh,
        email: data['email']?.toString() ?? (await TokenStore.email() ?? ''),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}

List<Map<String, dynamic>> decodeJsonList(String body) {
  if (body.isEmpty) return const [];
  try {
    final decoded = jsonDecode(body);
    if (decoded is List) {
      return decoded
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    }
  } catch (_) {}
  return const [];
}

Map<String, dynamic> decodeJsonMap(String body) {
  if (body.isEmpty) return {};
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
  } catch (_) {}
  return {};
}

/// Base timeout plus time to upload [bytes] on a slow (~8 KB/s) link, so big
/// first syncs don't time out on poor connections. Capped at 2 minutes.
Duration _timeoutFor(int bytes) {
  final extra = Duration(seconds: bytes ~/ 8192);
  final total = AppEnvironment.apiTimeout + extra;
  const cap = Duration(minutes: 2);
  return total > cap ? cap : total;
}
