import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Public client settings, matching the deployed NeuroClass web client.
/// Never put a service-role key, Google secret, or database password here.
const neuroSupabaseUrl = String.fromEnvironment(
  'NEUROCLASS_SUPABASE_URL',
  defaultValue: 'https://hdjtgyvdlxwntfriqhff.supabase.co',
);
const neuroSupabasePublishableKey = String.fromEnvironment(
  'NEUROCLASS_SUPABASE_PUBLISHABLE_KEY',
  defaultValue: 'sb_publishable_t2cJNXXRJV_ZmOKyKEAHjA_81pd2cbl',
);
const neuroApiBaseUrl = String.fromEnvironment(
  'NEUROCLASS_API_URL',
  defaultValue: 'https://neuroclass-swart.vercel.app',
);

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message, [this.code]);
  final int statusCode;
  final String message;
  final String? code;
  int get status => statusCode;
  @override
  String toString() => message;
}

typedef AccessSession = ({String userId, String token});
typedef SessionReader = Future<AccessSession> Function(bool refresh);

class NeuroApi {
  NeuroApi(
    this.client, {
    String? baseUrl,
    http.Client? transport,
    this.timeout = const Duration(seconds: 20),
  }) : _origin = _productionOrigin(baseUrl),
       _transport = transport ?? http.Client(),
       _ownsClient = transport == null,
       _testSession = null;
  @visibleForTesting
  NeuroApi.withAccess(
    this.client, {
    required SessionReader session,
    required this._transport,
    required String baseUrl,
    this.timeout = const Duration(seconds: 2),
  }) : _origin = _safeOrigin(baseUrl),
       _ownsClient = false,
       _testSession = session;

  final SupabaseClient client;
  final Uri _origin;
  final http.Client _transport;
  final bool _ownsClient;
  final Duration timeout;
  final SessionReader? _testSession;
  Future<AuthResponse>? _refresh;

  static Uri _productionOrigin(String? override) {
    final configured = _safeOrigin(neuroApiBaseUrl);
    final candidate = _safeOrigin(override ?? neuroApiBaseUrl);
    if (candidate.origin != configured.origin) {
      throw const FormatException('Use the configured NeuroClass API origin.');
    }
    return candidate;
  }

  static Uri _safeOrigin(String input) {
    final u = Uri.tryParse(input.trim());
    if (u == null ||
        !u.hasAuthority ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        (u.path.isNotEmpty && u.path != '/') ||
        (u.scheme != 'https' &&
            !(u.scheme == 'http' &&
                ['localhost', '127.0.0.1', '::1'].contains(u.host)))) {
      throw const FormatException('Use a valid HTTPS API origin.');
    }
    return u.replace(path: '/');
  }

  Uri _url(String path, Map<String, String>? query) {
    final u = Uri.tryParse(path);
    if (u == null ||
        !path.startsWith('/api/') ||
        path.contains('\\') ||
        u.hasScheme ||
        u.hasAuthority ||
        u.hasFragment ||
        u.pathSegments.any(
          (p) => p == '..' || p == '.' || p.contains('/') || p.contains('\\'),
        )) {
      throw const ApiException(400, 'Invalid NeuroClass API path.', 'bad_path');
    }
    final resolved = _origin.resolveUri(u);
    if (resolved.origin != _origin.origin ||
        !resolved.path.startsWith('/api/')) {
      throw const ApiException(
        400,
        'Invalid NeuroClass API origin.',
        'bad_path',
      );
    }
    return query == null
        ? resolved
        : resolved.replace(
            queryParameters: {...resolved.queryParameters, ...query},
          );
  }

  Future<AccessSession> _session(bool force) async {
    if (_testSession != null) return _testSession(force);
    var s = client.auth.currentSession;
    if (s == null) {
      throw const ApiException(401, 'Sign in to use NeuroClass.', 'signed_out');
    }
    final uid = s.user.id;
    if (force || s.isExpired) {
      try {
        final flight = _refresh ??= client.auth.refreshSession();
        try {
          s = (await flight.timeout(timeout)).session;
        } finally {
          if (identical(_refresh, flight)) _refresh = null;
        }
      } on TimeoutException {
        throw const ApiException(
          0,
          'Session refresh timed out. Check your connection.',
          'timeout',
        );
      } on AuthException {
        throw const ApiException(
          401,
          'Your session is no longer valid. Sign in again.',
          'unauthorized',
        );
      } catch (_) {
        throw const ApiException(
          0,
          'Cannot reach authentication. Check your connection.',
          'network',
        );
      }
    }
    if (s == null ||
        s.user.id != uid ||
        client.auth.currentSession?.user.id != uid) {
      throw const ApiException(
        401,
        'Your account changed. Reopen this screen.',
        'session_changed',
      );
    }
    return (userId: uid, token: s.accessToken);
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      _json('GET', path, query: query);
  Future<dynamic> post(String path, {Object? body}) =>
      _json('POST', path, body: body);
  Future<dynamic> put(String path, {Object? body}) =>
      _json('PUT', path, body: body);
  Future<dynamic> patch(String path, {Object? body}) =>
      _json('PATCH', path, body: body);
  Future<dynamic> delete(String path, {Object? body}) =>
      _json('DELETE', path, body: body);

  Future<dynamic> _json(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    final uri = _url(path, query);
    return _run(
      method,
      () => http.Request(method, uri)
        ..headers.addAll(
          body == null
              ? {}
              : {'Content-Type': 'application/json; charset=utf-8'},
        )
        ..bodyBytes = body == null
            ? const <int>[]
            : utf8.encode(jsonEncode(body)),
    );
  }

  Future<dynamic> multipart(
    String path, {
    Map<String, String> fields = const {},
    List<http.MultipartFile> files = const [],
    List<int>? bytes,
    String? filename,
    String? mimeType,
    String fileField = 'file',
    String method = 'POST',
  }) async {
    if (!['POST', 'PUT', 'PATCH'].contains(method)) {
      throw const ApiException(400, 'Invalid upload method.');
    }
    if ((filename ?? '').contains(RegExp(r'[\r\n]')) ||
        fileField.contains(RegExp(r'[\r\n]'))) {
      throw const ApiException(400, 'Invalid upload name.');
    }
    final uri = _url(path, null);
    return _run(
      method,
      () => http.MultipartRequest(method, uri)
        ..fields.addAll(fields)
        ..files.addAll(files)
        ..files.addAll(
          bytes == null
              ? []
              : [
                  http.MultipartFile.fromBytes(
                    fileField,
                    bytes,
                    filename: filename ?? 'upload.bin',
                    contentType: mimeType == null
                        ? null
                        : http.MediaType.parse(mimeType),
                  ),
                ],
        ),
    );
  }

  Future<dynamic> _run(String method, http.BaseRequest Function() build) async {
    final safeRead = method == 'GET';
    var session = await _session(false);
    final uid = session.userId;
    for (var n = 0; n < 2; n++) {
      if (n > 0 && session.userId != uid) {
        throw const ApiException(
          401,
          'Your account changed. Reopen this screen.',
          'session_changed',
        );
      }
      final request = build()..followRedirects = false;
      request.headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer ${session.token}',
      });
      late http.Response r;
      try {
        r = await _transport
            .send(request)
            .then(http.Response.fromStream)
            .timeout(timeout);
      } catch (e) {
        if (safeRead && n == 0) {
          session = await _session(false);
          continue;
        }
        throw ApiException(
          0,
          safeRead
              ? 'Cannot reach NeuroClass. Check your connection and retry.'
              : 'NeuroClass did not confirm this change. Refresh its status before trying again.',
          e is TimeoutException ? 'timeout' : 'network',
        );
      }
      if (_testSession == null && client.auth.currentSession?.user.id != uid) {
        throw const ApiException(
          401,
          'Your account changed. Reopen this screen.',
          'session_changed',
        );
      }
      if (safeRead &&
          n == 0 &&
          (r.statusCode == 401 ||
              [408, 502, 503, 504].contains(r.statusCode))) {
        session = await _session(r.statusCode == 401);
        continue;
      }
      dynamic data;
      if (r.bodyBytes.isNotEmpty) {
        try {
          data = jsonDecode(utf8.decode(r.bodyBytes));
        } on FormatException {
          if (r.statusCode >= 200 && r.statusCode < 300) {
            throw const ApiException(
              502,
              'NeuroClass returned an unreadable response.',
              'bad_response',
            );
          }
        }
      }
      if (r.statusCode >= 200 && r.statusCode < 300) return data;
      // Never include headers, request bodies, credentials, raw HTML or wire errors in exception text.
      final code =
          data is Map &&
              data['code'] is String &&
              RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(data['code'] as String)
          ? data['code'] as String
          : null;
      final fallback = switch (r.statusCode) {
        401 => 'Your session expired. Sign in again.',
        403 => 'Your account does not have permission for this action.',
        404 => 'This item is unavailable.',
        409 => 'The item changed. Refresh before trying again.',
        413 => 'This file is too large.',
        429 => 'Too many requests. Wait before trying again.',
        _ => 'NeuroClass could not complete this request (${r.statusCode}).',
      };
      var message = fallback;
      if (r.statusCode >= 400 &&
          r.statusCode < 500 &&
          r.statusCode != 401 &&
          r.statusCode != 403 &&
          data is Map) {
        final candidate = data['error'] ?? data['message'];
        if (candidate is String &&
            candidate.isNotEmpty &&
            candidate.length <= 200 &&
            !candidate.contains(session.token) &&
            !RegExp(
              r'[<>\r\n]|Bearer\s|eyJ[A-Za-z0-9_-]{12,}\.|(?:token|secret|password)\s*[:=]',
              caseSensitive: false,
            ).hasMatch(candidate)) {
          message = candidate;
        }
      }
      throw ApiException(r.statusCode, message, code);
    }
    throw const ApiException(503, 'NeuroClass is temporarily unavailable.');
  }

  void dispose() {
    if (_ownsClient) _transport.close();
  }
}
