import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_endpoints.dart';
import '../constants/app_colors.dart';

class SystemBranding {
  final String systemName;
  final String systemTagline;
  final String systemDescription;
  final String systemLogo;
  final String institutionName;
  final String appVersion;
  final String copyrightText;

  const SystemBranding({
    this.systemName = 'Cendekia',
    this.systemTagline = 'Central Data Elektronik dan Informasi Akademik',
    this.systemDescription = 'Sistem Informasi Akademik Terpadu',
    this.systemLogo = '',
    this.institutionName = '',
    this.appVersion = '',
    this.copyrightText = '',
  });

  factory SystemBranding.fromJson(Map<String, dynamic> json) {
    String clean(dynamic v, [String fallback = '']) {
      final s = v?.toString().trim() ?? '';
      return s.isNotEmpty ? s : fallback;
    }

    return SystemBranding(
      systemName: clean(json['system_name'], 'Cendekia'),
      systemTagline: clean(
        json['system_tagline'],
        'Central Data Elektronik dan Informasi Akademik',
      ),
      systemDescription: clean(
        json['system_description'],
        'Sistem Informasi Akademik Terpadu',
      ),
      systemLogo: clean(json['system_logo']),
      institutionName: clean(json['institution_name']),
      appVersion: clean(json['app_version']),
      copyrightText: clean(json['copyright_text']),
    );
  }

  Map<String, dynamic> toJson() => {
        'system_name': systemName,
        'system_tagline': systemTagline,
        'system_description': systemDescription,
        'system_logo': systemLogo,
        'institution_name': institutionName,
        'app_version': appVersion,
        'copyright_text': copyrightText,
      };

  bool get hasValidRemoteLogo {
    final trimmed = systemLogo.trim();
    if (trimmed.isEmpty || trimmed == '/logo.png' || trimmed == '/favicon.ico') {
      return false;
    }
    return trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('/static/') ||
        trimmed.startsWith('/uploads/');
  }

  String get resolvedLogoUrl {
    if (!hasValidRemoteLogo) return '';
    return ApiEndpoints.resolveMediaUrl(systemLogo);
  }

  Uint8List? get decodedBase64Logo {
    final trimmed = systemLogo.trim();
    if (!trimmed.startsWith('data:image')) return null;
    try {
      final commaIdx = trimmed.indexOf(',');
      if (commaIdx == -1) return null;
      final b64 = trimmed.substring(commaIdx + 1).replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(b64);
      return bytes.isNotEmpty ? bytes : null;
    } catch (_) {
      return null;
    }
  }
}

class SystemSettingsService {
  static const String _cacheKey = 'siak_system_settings_cache_v1';

  static final ValueNotifier<SystemBranding> brandingNotifier =
      ValueNotifier<SystemBranding>(const SystemBranding());

  static SystemBranding get current => brandingNotifier.value;

  static Future<SystemBranding> loadCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final branding = SystemBranding.fromJson(decoded);
          brandingNotifier.value = branding;
          return branding;
        }
      }
    } catch (_) {
      // Gunakan default branding bila cache rusak
    }
    return brandingNotifier.value;
  }

  static Future<SystemBranding> fetchAndSync({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    try {
      final res = await http
          .get(
            Uri.parse(ApiEndpoints.systemSettings),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(timeout);

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          final branding = SystemBranding.fromJson(decoded);
          brandingNotifier.value = branding;
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(_cacheKey, jsonEncode(branding.toJson()));
          } catch (_) {}
          return branding;
        }
      }
    } catch (_) {
      // Tetap gunakan cache terakhir atau default bila offline
    }
    return brandingNotifier.value;
  }
}

/// Widget reusable untuk menampilkan logo sistem dari `/api/system-settings`
/// (mendukung URL `/static/...`, URL eksternal, maupun `data:image/...;base64`).
class SystemLogoBox extends StatelessWidget {
  final SystemBranding branding;
  final double size;
  final double padding;
  final double borderRadius;
  final Color backgroundColor;
  final Color? borderColor;
  final Color fallbackIconColor;
  final IconData fallbackIcon;
  final List<BoxShadow>? boxShadow;

  const SystemLogoBox({
    super.key,
    required this.branding,
    this.size = 76,
    this.padding = 10,
    this.borderRadius = 20,
    this.backgroundColor = Colors.white,
    this.borderColor,
    this.fallbackIconColor = AppColors.primary,
    this.fallbackIcon = Icons.school_rounded,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final base64Bytes = branding.decodedBase64Logo;
    final remoteUrl = branding.resolvedLogoUrl;
    final iconSize = (size - (padding * 2)).clamp(18.0, 56.0);

    Widget buildFallback() => Icon(
          fallbackIcon,
          size: iconSize * 0.82,
          color: fallbackIconColor,
        );

    Widget child;
    if (base64Bytes != null) {
      child = Image.memory(
        base64Bytes,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => buildFallback(),
      );
    } else if (remoteUrl.isNotEmpty) {
      child = Image.network(
        remoteUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => buildFallback(),
      );
    } else {
      child = buildFallback();
    }

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
        boxShadow: boxShadow,
      ),
      child: Center(child: child),
    );
  }
}
