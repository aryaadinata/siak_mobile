import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_endpoints.dart';
import 'api_service.dart';
import 'storage_service.dart';
import 'system_settings_service.dart';
import '../../features/auth/models/user_model.dart';

/// Mengambil metadata ekosistem & mengonversi logo remote (/static/uploads/...)
/// menjadi base64 lokal SEKALI saja agar Portal Kartu Modul Siswa dapat menampilkan
/// logo resmi setiap modul 100% dari cache HP (0 request ke server SIAK saat dibuka).
class EcosystemCacheService {
  static bool _isRemoteUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == '/logo.png' || trimmed == '/favicon.ico') {
      return false;
    }
    return trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('/static/') ||
        trimmed.startsWith('/uploads/');
  }

  static Future<String?> _downloadAsDataUri(String rawUrl) async {
    final resolved = ApiEndpoints.resolveMediaUrl(rawUrl);
    if (resolved.isEmpty) return null;
    try {
      final res = await http.get(Uri.parse(resolved)).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final contentType = res.headers['content-type'] ?? 'image/png';
        final mime = contentType.split(';').first.trim();
        return 'data:${mime.startsWith('image/') ? mime : 'image/png'};base64,${base64Encode(res.bodyBytes)}';
      }
    } catch (_) {}
    return null;
  }

  static Future<Map<String, dynamic>?> fetchAndCacheForStudent(UserModel user) async {
    try {
      final res = await ApiService.get(
        ApiEndpoints.ecosystemApps(
          role: 'student',
          userId: user.id,
          nisn: user.nisn ?? user.nis ?? user.identifier,
        ),
      ).timeout(const Duration(seconds: 6));

      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return null;

      final enriched = Map<String, dynamic>.from(decoded);
      final rawApps = decoded['apps'];
      final enrichedApps = <String, dynamic>{};
      final downloadTasks = <Future<void>>[];

      if (rawApps is Map) {
        for (final entry in rawApps.entries) {
          final key = entry.key.toString().toLowerCase();
          final val = entry.value;
          if (val is Map) {
            final appMap = Map<String, dynamic>.from(val);
            final rawLogo = appMap['logo']?.toString().trim() ?? '';
            if (rawLogo.startsWith('data:image')) {
              appMap['logo_b64'] = rawLogo;
            } else if (_isRemoteUrl(rawLogo)) {
              downloadTasks.add(() async {
                final dataUri = await _downloadAsDataUri(rawLogo);
                if (dataUri != null) {
                  appMap['logo_b64'] = dataUri;
                }
              }());
            }
            enrichedApps[key] = appMap;
          }
        }
      }

      // Ikut cache logo sistem utama agar header portal juga 100% offline
      final sysBranding = await SystemSettingsService.fetchAndSync(timeout: const Duration(seconds: 4));
      if (sysBranding.systemLogo.startsWith('data:image')) {
        enriched['system_logo_b64'] = sysBranding.systemLogo;
      } else if (_isRemoteUrl(sysBranding.systemLogo)) {
        downloadTasks.add(() async {
          final dataUri = await _downloadAsDataUri(sysBranding.systemLogo);
          if (dataUri != null) {
            enriched['system_logo_b64'] = dataUri;
          }
        }());
      }

      // Ikut cache foto profil siswa agar banner Portal tampil lokal (0 request SIAK di pembukaan berikutnya)
      final rawStudentPhoto = user.photo?.trim() ?? '';
      if (rawStudentPhoto.startsWith('data:image')) {
        enriched['student_photo_src'] = rawStudentPhoto;
        enriched['student_photo_b64'] = rawStudentPhoto;
      } else if (_isRemoteUrl(rawStudentPhoto)) {
        enriched['student_photo_src'] = rawStudentPhoto;
        downloadTasks.add(() async {
          final dataUri = await _downloadAsDataUri(rawStudentPhoto);
          if (dataUri != null) {
            enriched['student_photo_b64'] = dataUri;
          }
        }());
      }

      if (downloadTasks.isNotEmpty) {
        await Future.wait(downloadTasks);
      }

      enriched['apps'] = enrichedApps;
      enriched['_logos_cached_v1'] = true;
      enriched['_logos_cached_v2'] = true;
      enriched['_logos_cached_v3'] = true;
      await StorageService.saveEcosystemCache(enriched);
      return enriched;
    } catch (_) {
      return null;
    }
  }
}
