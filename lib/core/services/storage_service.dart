import 'dart:convert';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'teacher_schedule_notification_service.dart';
import 'library_loan_notification_service.dart';

class StorageService {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _tokenKey = "siak_auth_token";
  static const String _userKey = "siak_user_data";
  static const String _serverUrlKey = "siak_server_url";
  static const String _ecosystemCacheKey = "siak_ecosystem_cache";

  // Kunci sesi terisolasi untuk CBT Mandiri (tidak membebani SIAK)
  static const String _cbtServerUrlKey = "cbt_server_url";
  static const String _cbtTokenKey = "cbt_auth_token";
  static const String _cbtUserKey = "cbt_user_data";
  static const String _cbtDirectModeKey = "cbt_direct_mode";
  static const String _cbtDeviceIdKey = "cbt_device_id";

  static Future<void> _writeSecureToken(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await _secureStorage.write(key: key, value: value);
      // Hapus salinan plaintext lama di SharedPreferences agar token hanya tersimpan terenkripsi
      if (prefs.containsKey(key)) {
        await prefs.remove(key);
      }
    } catch (_) {
      await prefs.setString(key, value);
    }
  }

  static Future<String?> _readSecureToken(String key) async {
    try {
      final secureVal = await _secureStorage.read(key: key);
      if (secureVal != null && secureVal.isNotEmpty) {
        return secureVal;
      }
    } catch (_) {
      // Fallback ke SharedPreferences bila Keystore/Keychain belum tersedia
    }
    // Migrasi otomatis satu kali dari SharedPreferences lama ke penyimpanan terenkripsi
    final prefs = await SharedPreferences.getInstance();
    final legacyVal = prefs.getString(key);
    if (legacyVal != null && legacyVal.isNotEmpty) {
      try {
        await _secureStorage.write(key: key, value: legacyVal);
        await prefs.remove(key);
      } catch (_) {}
      return legacyVal;
    }
    return null;
  }

  static Future<void> _deleteSecureToken(String key) async {
    try {
      await _secureStorage.delete(key: key);
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(key)) {
      await prefs.remove(key);
    }
  }

  static Future<void> saveAuth(String token, Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    await _writeSecureToken(_tokenKey, token);
    await prefs.setString(_userKey, jsonEncode(user));
    await prefs.setBool(_cbtDirectModeKey, false);
  }

  static Future<void> saveUser(Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user));
  }

  static Future<String?> getToken() async {
    return _readSecureToken(_tokenKey);
  }

  static Future<Map<String, dynamic>?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userStr = prefs.getString(_userKey);
    if (userStr != null) {
      try {
        return jsonDecode(userStr) as Map<String, dynamic>;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static Future<String?> getServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_serverUrlKey);
  }

  static Future<void> saveServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverUrlKey, url);
  }

  static Future<void> clearAuth() async {
    final prefs = await SharedPreferences.getInstance();
    await _deleteSecureToken(_tokenKey);
    await prefs.remove(_userKey);
    await prefs.remove(_ecosystemCacheKey);
    await _deleteSecureToken(_cbtTokenKey);
    await prefs.remove(_cbtUserKey);
    await prefs.setBool(_cbtDirectModeKey, false);
    await TeacherScheduleNotificationService.cancelAllTeacherReminders();
    await LibraryLoanNotificationService.cancelAllLibraryReminders();
  }

  static Future<void> saveEcosystemCache(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ecosystemCacheKey, jsonEncode(data));
  }

  static Future<Map<String, dynamic>?> getEcosystemCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_ecosystemCacheKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
    }
    return null;
  }

  /// Cek kedaluwarsa JWT secara lokal (0 HTTP request) berdasarkan klaim `exp`.
  static bool isJwtExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final normalized = base64Url.normalize(parts[1]);
      final payloadStr = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(payloadStr);
      if (payload is Map<String, dynamic> && payload['exp'] != null) {
        final exp = int.tryParse('${payload['exp']}');
        if (exp != null) {
          final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          return nowSec >= exp;
        }
      }
    } catch (_) {}
    return false;
  }

  static Future<bool> isLoggedIn() async {
    final token = await getToken();
    if (token == null || token.isEmpty) return false;
    if (isJwtExpired(token)) {
      await clearAuth();
      return false;
    }
    return true;
  }

  static Future<Set<String>> getReadAnnouncementKeys(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList('siak_read_announcements_$userId');
    return list != null ? list.toSet() : <String>{};
  }

  static Future<void> saveReadAnnouncementKeys(String userId, Set<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    // Simpan maksimal 200 kunci terbaru agar tetap ringan
    final trimmed = keys.length > 200 ? keys.toList().sublist(keys.length - 200) : keys.toList();
    await prefs.setStringList('siak_read_announcements_$userId', trimmed);
  }

  static Future<Set<String>> getDismissedAnnouncementKeys(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList('siak_dismissed_announcements_$userId');
    return list != null ? list.toSet() : <String>{};
  }

  static Future<void> saveDismissedAnnouncementKeys(String userId, Set<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = keys.length > 200 ? keys.toList().sublist(keys.length - 200) : keys.toList();
    await prefs.setStringList('siak_dismissed_announcements_$userId', trimmed);
  }

  // ---- CBT Mandiri Storage ----

  static Future<String?> getCbtServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_cbtServerUrlKey);
  }

  static Future<void> saveCbtServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cbtServerUrlKey, url);
  }

  static Future<void> saveCbtAuth(
    String token,
    Map<String, dynamic> user, {
    required bool directMode,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await _writeSecureToken(_cbtTokenKey, token);
    await prefs.setString(_cbtUserKey, jsonEncode(user));
    await prefs.setBool(_cbtDirectModeKey, directMode);
  }

  static Future<String?> getCbtToken() async {
    return _readSecureToken(_cbtTokenKey);
  }

  static Future<Map<String, dynamic>?> getCbtUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userStr = prefs.getString(_cbtUserKey);
    if (userStr != null) {
      try {
        return jsonDecode(userStr) as Map<String, dynamic>;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static Future<bool> isCbtDirectMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_cbtDirectModeKey) ?? false;
  }

  static Future<void> clearCbtAuth() async {
    final prefs = await SharedPreferences.getInstance();
    await _deleteSecureToken(_cbtTokenKey);
    await prefs.remove(_cbtUserKey);
    await prefs.setBool(_cbtDirectModeKey, false);
  }

  /// Device ID persisten untuk proteksi Single Device CBT
  static Future<String> getOrCreateCbtDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_cbtDeviceIdKey);
    if (existing != null && existing.trim().isNotEmpty) {
      return existing;
    }
    final rnd = Random.secure();
    final chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final suffix = List.generate(12, (_) => chars[rnd.nextInt(chars.length)]).join();
    final created = 'mob_$suffix';
    await prefs.setString(_cbtDeviceIdKey, created);
    return created;
  }

  static Future<void> saveCbtLastQuestion(int examId, int subjectId, int idx, int? qId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('cbt_last_idx_${examId}_$subjectId', idx);
    if (qId != null) {
      await prefs.setInt('cbt_last_qid_${examId}_$subjectId', qId);
    }
  }

  static Future<Map<String, int?>> getCbtLastQuestion(int examId, int subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'idx': prefs.getInt('cbt_last_idx_${examId}_$subjectId'),
      'qid': prefs.getInt('cbt_last_qid_${examId}_$subjectId'),
    };
  }

  static Future<void> clearCbtLastQuestion(int examId, int subjectId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('cbt_last_idx_${examId}_$subjectId');
    await prefs.remove('cbt_last_qid_${examId}_$subjectId');
  }
}
