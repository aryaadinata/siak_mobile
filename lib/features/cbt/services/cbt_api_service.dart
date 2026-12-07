import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/storage_service.dart';

/// Handle koneksi SSE (Server-Sent Events) real-time untuk lobi ujian CBT.
class CbtSseConnection {
  final http.Client _client;
  StreamSubscription<String>? _subscription;
  bool _closed = false;

  CbtSseConnection(this._client);

  bool get isClosed => _closed;

  void attach(StreamSubscription<String> sub) {
    _subscription = sub;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _subscription?.cancel();
    } catch (_) {}
    try {
      _client.close();
    } catch (_) {}
  }
}

/// HTTP Client khusus Microservice CBT (Port 5005 / cbtBaseUrl).
/// Terisolasi 100% dari ApiService SIAK sehingga seluruh trafik ujian tidak pernah
/// membebani server apiNextSiak (Port 5000).
class CbtApiService {
  static Future<Map<String, String>> _headers({String? overrideToken}) async {
    final token = overrideToken ?? await StorageService.getCbtToken();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache',
      'X-CBT-Client': 'siak_mobile',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  static Future<http.Response> get(String url, {Duration timeout = const Duration(seconds: 12)}) async {
    final headers = await _headers();
    return await http.get(Uri.parse(url), headers: headers).timeout(timeout);
  }

  static Future<http.Response> post(
    String url,
    Map<String, dynamic> body, {
    String? overrideToken,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final headers = await _headers(overrideToken: overrideToken);
    return await http
        .post(Uri.parse(url), headers: headers, body: jsonEncode(body))
        .timeout(timeout);
  }

  /// Membuka aliran SSE real-time ke /api/cbt/student/exam-events agar perubahan status
  /// sesi ujian (Mulai Sesi / Hentikan Sesi / Buka Kunci) langsung diterima dalam < 1 detik.
  static Future<CbtSseConnection?> subscribeExamEvents({
    required void Function(String eventName, Map<String, dynamic> payload) onEvent,
    required void Function(bool connected) onConnectionChanged,
    required void Function() onDisconnected,
  }) async {
    final token = await StorageService.getCbtToken();
    if (token == null || token.isEmpty) return null;

    final client = http.Client();
    final conn = CbtSseConnection(client);

    try {
      final request = http.Request('GET', Uri.parse(ApiEndpoints.cbtExamEvents));
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'text/event-stream';
      request.headers['Cache-Control'] = 'no-cache';

      final streamedRes = await client.send(request).timeout(const Duration(seconds: 10));
      if (conn.isClosed) {
        client.close();
        return null;
      }
      if (streamedRes.statusCode != 200) {
        client.close();
        onConnectionChanged(false);
        onDisconnected();
        return null;
      }

      onConnectionChanged(true);
      String currentEvent = 'message';

      final sub = streamedRes.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          if (conn.isClosed) return;
          if (line.isEmpty) {
            currentEvent = 'message';
            return;
          }
          if (line.startsWith(':')) {
            // Keepalive ping dari server
            return;
          }
          if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
            return;
          }
          if (line.startsWith('data:')) {
            final rawJson = line.substring(5).trim();
            if (rawJson.isEmpty) return;
            try {
              final decoded = jsonDecode(rawJson);
              if (decoded is Map<String, dynamic>) {
                onEvent(currentEvent, decoded);
              }
            } catch (_) {}
          }
        },
        onError: (_) {
          if (!conn.isClosed) {
            onConnectionChanged(false);
            conn.close();
            onDisconnected();
          }
        },
        onDone: () {
          if (!conn.isClosed) {
            onConnectionChanged(false);
            conn.close();
            onDisconnected();
          }
        },
        cancelOnError: true,
      );

      conn.attach(sub);
      return conn;
    } catch (_) {
      onConnectionChanged(false);
      await conn.close();
      onDisconnected();
      return null;
    }
  }

  /// Login langsung ke server CBT (Mode Kartu Ujian: 0 request ke server SIAK)
  static Future<Map<String, dynamic>> loginDirect({
    required String username,
    required String password,
    String loginMode = 'exam_card',
  }) async {
    final res = await http
        .post(
          Uri.parse(ApiEndpoints.cbtLogin),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'username': username.trim(),
            'password': password.trim(),
            'login_mode': loginMode,
          }),
        )
        .timeout(const Duration(seconds: 12));

    final decoded = jsonDecode(res.body);
    if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true && decoded['token'] != null) {
      final token = decoded['token'].toString();
      final user = (decoded['user'] is Map<String, dynamic>)
          ? decoded['user'] as Map<String, dynamic>
          : <String, dynamic>{'name': username, 'role': 'student'};
      await StorageService.saveCbtAuth(token, user, directMode: true);
      return decoded;
    }
    final errMsg = (decoded is Map<String, dynamic>)
        ? (decoded['detail'] ?? decoded['error'] ?? decoded['message'] ?? 'Login CBT gagal.')
        : 'Login CBT gagal (Status: ${res.statusCode}).';
    throw Exception(errMsg.toString());
  }

  /// Tukar token SSO SIAK yang sudah ada secara lokal di apiCbt (0 request ke server SIAK!)
  static Future<Map<String, dynamic>> exchangeSiakTokenToCbt() async {
    final siakToken = await StorageService.getToken();
    if (siakToken == null || siakToken.isEmpty) {
      throw Exception('Sesi login belum ditemukan. Silakan masuk terlebih dahulu.');
    }
    final res = await post(
      ApiEndpoints.cbtSsoExchange,
      const {},
      overrideToken: siakToken,
    );
    final decoded = jsonDecode(res.body);
    if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true && decoded['token'] != null) {
      final token = decoded['token'].toString();
      final user = (decoded['user'] is Map<String, dynamic>)
          ? decoded['user'] as Map<String, dynamic>
          : <String, dynamic>{};
      await StorageService.saveCbtAuth(token, user, directMode: false);
      return decoded;
    }
    final errMsg = (decoded is Map<String, dynamic>)
        ? (decoded['detail'] ?? decoded['error'] ?? 'Gagal menghubungkan sesi ke server CBT.')
        : 'Gagal terhubung ke server CBT (Status: ${res.statusCode}).';
    throw Exception(errMsg.toString());
  }
}
