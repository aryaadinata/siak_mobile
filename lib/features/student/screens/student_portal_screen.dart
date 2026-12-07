import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/ecosystem_cache_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/system_settings_service.dart';
import '../../auth/models/user_model.dart';
import '../../auth/screens/login_screen.dart';
import '../../cbt/screens/cbt_home_screen.dart';
import '../../cbt/services/cbt_api_service.dart';
import 'student_account_screen.dart';
import 'student_dashboard_screen.dart';

class _PortalModuleMeta {
  final String id;
  final String name;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final Color accentEnd;
  final Color softBg;
  final Color borderColor;
  final String? badge;

  const _PortalModuleMeta({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.accentEnd,
    required this.softBg,
    required this.borderColor,
    this.badge,
  });
}

/// Halaman Awal Siswa (Portal Kartu Modul / Super-App Launcher).
/// Membaca profil & logo modul resmi 100% dari cache lokal perangkat (0 request ke SIAK saat dibuka).
/// API masing-masing modul baru dipanggil saat siswa mengetuk kartu modulnya.
class StudentPortalScreen extends StatefulWidget {
  const StudentPortalScreen({super.key});

  @override
  State<StudentPortalScreen> createState() => _StudentPortalScreenState();
}

class _StudentPortalScreenState extends State<StudentPortalScreen> {
  UserModel? _user;
  String _schoolType = 'SMA';
  bool _isPklStudent = false;
  Map<String, Map<String, String>> _cachedApps = {};
  final Map<String, Uint8List> _decodedLogos = {};
  Uint8List? _decodedPhoto;
  String _resolvedPhotoUrl = '';
  bool _hasPromptedPasswordReminder = false;

  @override
  void initState() {
    super.initState();
    _initPortal();
  }

  Future<void> _initPortal() async {
    final ecoData = await _loadLocalCacheOnly();

    // Tampilkan pengingat ganti kata sandi 1x saat masuk portal jika masih memakai sandi bawaan (Tanggal Lahir)
    if (mounted && (_user?.mustChangePassword == true) && !_hasPromptedPasswordReminder) {
      _hasPromptedPasswordReminder = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _user?.mustChangePassword == true) {
          _showDefaultPasswordReminderDialog();
        }
      });
    }

    // Hanya sinkronkan logo & foto profil SEKALI jika perangkat belum pernah meng-cache v3.
    // Pada pembukaan berikutnya (termasuk saat ujian massal SAS), 0 request ke server SIAK!
    if ((ecoData == null || ecoData['_logos_cached_v3'] != true) && _user != null) {
      final synced = await EcosystemCacheService.fetchAndCacheForStudent(_user!);
      if (synced != null && mounted) {
        await _loadLocalCacheOnly();
      }
    }
  }

  Future<void> _openChangePasswordScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const StudentAccountScreen()),
    );
    if (mounted) {
      await _loadLocalCacheOnly();
    }
  }

  Future<void> _showDefaultPasswordReminderDialog() async {
    final goNow = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.shield_outlined, color: Color(0xFFB45309), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Ganti Kata Sandi Default',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Akun Anda saat ini masih menggunakan kata sandi bawaan (Tanggal Lahir). Demi keamanan akun SIAK dan ujian CBT Anda, mohon segera ubah kata sandi menjadi kombinasi pribadi yang lebih aman.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      child: Text(
                        'Nanti Saja',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD97706),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.vpn_key_outlined, size: 16),
                      label: Text(
                        'Ganti Sandi',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (goNow == true && mounted) {
      await _openChangePasswordScreen();
    }
  }

  /// Hanya membaca SharedPreferences lokal — 0 HTTP request ke server SIAK!
  Future<Map<String, dynamic>?> _loadLocalCacheOnly() async {
    final userData = await StorageService.getUser();
    final ecoData = await StorageService.getEcosystemCache();

    UserModel? parsedUser;
    Uint8List? photoBytes;
    String resolvedPhotoUrl = '';
    if (userData != null) {
      parsedUser = UserModel.fromJson(userData);
      final rawPhoto = parsedUser.photo?.trim() ?? '';
      if (rawPhoto.startsWith('data:image')) {
        photoBytes = _decodeBase64Image(rawPhoto);
      } else if (rawPhoto.isNotEmpty) {
        final cachedSrc = ecoData?['student_photo_src']?.toString().trim() ?? '';
        final cachedB64 = ecoData?['student_photo_b64']?.toString().trim() ?? '';
        if (cachedB64.startsWith('data:image') && (cachedSrc.isEmpty || cachedSrc == rawPhoto)) {
          photoBytes = _decodeBase64Image(cachedB64);
        }
        final resolved = ApiEndpoints.resolveMediaUrl(rawPhoto);
        if (resolved.isNotEmpty && !resolved.startsWith('data:image')) {
          resolvedPhotoUrl = resolved;
        }
      }
    }

    String schoolType = 'SMA';
    bool isPklStudent = false;
    final parsedApps = <String, Map<String, String>>{};
    final decodedLogos = <String, Uint8List>{};
    Uint8List? sysLogoBytes;

    if (ecoData != null) {
      schoolType = (ecoData['school_type']?.toString() ?? 'SMA').toUpperCase();
      isPklStudent = ecoData['is_pkl_student'] == true;

      final sysB64 = ecoData['system_logo_b64']?.toString() ?? '';
      if (sysB64.startsWith('data:image')) {
        sysLogoBytes = _decodeBase64Image(sysB64);
      }

      final rawApps = ecoData['apps'];
      if (rawApps is Map) {
        for (final entry in rawApps.entries) {
          final key = entry.key.toString().toLowerCase();
          final val = entry.value;
          if (val is Map) {
            final logoB64 = val['logo_b64']?.toString().trim() ?? '';
            final logoRaw = val['logo']?.toString().trim() ?? '';
            parsedApps[key] = {
              'name': val['name']?.toString().trim() ?? '',
              'tagline': val['tagline']?.toString().trim() ?? '',
              'logo': logoRaw,
            };
            final candidate = logoB64.startsWith('data:image')
                ? logoB64
                : (logoRaw.startsWith('data:image') ? logoRaw : '');
            if (candidate.isNotEmpty) {
              final bytes = _decodeBase64Image(candidate);
              if (bytes != null) decodedLogos[key] = bytes;
            }
          }
        }
      }
    }

    // Fallback logo sistem dari SystemSettingsService jika base64
    sysLogoBytes ??= SystemSettingsService.current.decodedBase64Logo;
    if (!decodedLogos.containsKey('siak') && sysLogoBytes != null) {
      decodedLogos['siak'] = sysLogoBytes;
    }

    if (!mounted) return ecoData;
    setState(() {
      _user = parsedUser;
      _decodedPhoto = photoBytes;
      _resolvedPhotoUrl = resolvedPhotoUrl;
      _schoolType = schoolType;
      _isPklStudent = isPklStudent;
      _cachedApps = parsedApps;
      _decodedLogos
        ..clear()
        ..addAll(decodedLogos);
    });
    return ecoData;
  }

  Uint8List? _decodeBase64Image(String dataUri) {
    try {
      final idx = dataUri.indexOf(',');
      if (idx == -1) return null;
      final b64 = dataUri.substring(idx + 1).replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(b64);
      return bytes.isNotEmpty ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h >= 4 && h < 11) return 'Selamat Pagi';
    if (h >= 11 && h < 15) return 'Selamat Siang';
    if (h >= 15 && h < 18) return 'Selamat Sore';
    return 'Selamat Malam';
  }

  String _moduleName(String id, String fallback, SystemBranding branding) {
    if (id == 'siak' && branding.systemName.isNotEmpty) {
      return branding.systemName;
    }
    final cached = _cachedApps[id]?['name'] ?? '';
    return cached.isNotEmpty ? cached : fallback;
  }

  Future<void> _openModule(String id) async {
    if (id == 'cbt') {
      await _openCbtViaLocalSso();
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudentDashboardScreen(initialModule: id),
      ),
    );
    // Segarkan cache lokal setelah kembali dari modul
    if (mounted) {
      await _loadLocalCacheOnly();
    }
  }

  /// Masuk ke CBT Mandiri lewat /api/cbt/auth/sso-exchange di Port 5005 (0 request ke SIAK)
  Future<void> _openCbtViaLocalSso() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFF1B3B6F)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Membuka Ruang Ujian CBT...',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Menghubungkan ke server ujian',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      await CbtApiService.exchangeSiakTokenToCbt();
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const CbtHomeScreen(isDirectCbtMode: false),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      final msg = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.danger,
          duration: const Duration(seconds: 5),
          content: Text(
            msg.isNotEmpty
                ? msg
                : 'Gagal terhubung ke Server CBT (${ApiEndpoints.cbtBaseUrl}). Pastikan server CBT aktif.',
          ),
        ),
      );
    }
  }

  Future<void> _handleLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Keluar dari Akun?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text(
          'Anda akan keluar dari sesi siswa dan kembali ke halaman login.',
          style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await StorageService.clearAuth();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  Widget _buildModuleLogo(_PortalModuleMeta mod) {
    final base64Bytes = _decodedLogos[mod.id];
    if (base64Bytes != null && base64Bytes.isNotEmpty) {
      return Container(
        width: 60,
        height: 60,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: mod.borderColor),
          boxShadow: [
            BoxShadow(
              color: mod.accent.withValues(alpha: 0.14),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            base64Bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => _buildGradientFallbackIcon(mod),
          ),
        ),
      );
    }
    return _buildGradientFallbackIcon(mod);
  }

  Widget _buildGradientFallbackIcon(_PortalModuleMeta mod) {
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [mod.accent, mod.accentEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: mod.accent.withValues(alpha: 0.28),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Icon(mod.icon, color: Colors.white, size: 32),
    );
  }

  Widget _buildModuleCard(_PortalModuleMeta mod) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: () => _openModule(mod.id),
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              colors: [Colors.white, mod.softBg.withValues(alpha: 0.8)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            border: Border.all(color: mod.borderColor.withValues(alpha: 0.95), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: mod.accent.withValues(alpha: 0.09),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildModuleLogo(mod),
                const SizedBox(height: 9),
                Text(
                  mod.name,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  mod.subtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: mod.accent.withValues(alpha: 0.85),
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = _user?.name ?? 'Siswa';
    final className = (_user?.className?.trim().isNotEmpty == true) ? _user!.className! : '-';
    final nisn = (_user?.nisn?.trim().isNotEmpty == true)
        ? _user!.nisn!
        : (_user?.nis?.trim().isNotEmpty == true ? _user!.nis! : (_user?.identifier ?? '-'));
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'S';

    return ValueListenableBuilder<SystemBranding>(
      valueListenable: SystemSettingsService.brandingNotifier,
      builder: (context, branding, _) {
        final modules = <_PortalModuleMeta>[
          _PortalModuleMeta(
            id: 'siak',
            name: _moduleName('siak', 'Cendekia', branding),
            subtitle: 'Portal SIAK',
            icon: Icons.school_rounded,
            accent: const Color(0xFF1B3B6F),
            accentEnd: const Color(0xFF1A2B4C),
            softBg: const Color(0xFFEEF2F8),
            borderColor: const Color(0xFFD3DCEB),
            badge: 'SIAK',
          ),
          _PortalModuleMeta(
            id: 'keuangan',
            name: _moduleName('keuangan', 'Sipanda', branding),
            subtitle: 'Keuangan & SPP',
            icon: Icons.account_balance_wallet_rounded,
            accent: const Color(0xFF059669),
            accentEnd: const Color(0xFF047857),
            softBg: const Color(0xFFECFDF5),
            borderColor: const Color(0xFFA7F3D0),
            badge: 'SPP',
          ),
          _PortalModuleMeta(
            id: 'perpustakaan',
            name: _moduleName('perpustakaan', 'Pustaloka', branding),
            subtitle: 'Perpustakaan',
            icon: Icons.local_library_rounded,
            accent: const Color(0xFFD97706),
            accentEnd: const Color(0xFFB45309),
            softBg: const Color(0xFFFFFBEB),
            borderColor: const Color(0xFFFDE68A),
            badge: 'Perpus',
          ),
          _PortalModuleMeta(
            id: 'cbt',
            name: _moduleName('cbt', 'CBT Ujian', branding),
            subtitle: 'Ujian Online',
            icon: Icons.laptop_chromebook_rounded,
            accent: const Color(0xFF4F46E5),
            accentEnd: const Color(0xFF312E81),
            softBg: const Color(0xFFEEF2FF),
            borderColor: const Color(0xFFC7D2FE),
            badge: 'CBT',
          ),
          if (_schoolType == 'SMK' && _isPklStudent)
            _PortalModuleMeta(
              id: 'pkl',
              name: _moduleName('pkl', 'Si-PKL', branding),
              subtitle: 'Vokasi & PKL',
              icon: Icons.business_center_rounded,
              accent: const Color(0xFF1B3B6F),
              accentEnd: const Color(0xFF1A2B4C),
              softBg: const Color(0xFFEEF2F8),
              borderColor: const Color(0xFFD3DCEB),
              badge: 'PKL',
            ),
        ];

        final brandWordmark = branding.systemName.isNotEmpty
            ? branding.systemName.toUpperCase()
            : 'SIAK';
        final institutionTitle = branding.institutionName.isNotEmpty
            ? branding.institutionName
            : 'Portal Aplikasi Siswa';

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
          child: Scaffold(
            backgroundColor: AppColors.primary,
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // ==================== HEADER NAVY ATAS (SELARAS MOCKUP SIAK) ====================
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 14, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    brandWordmark,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.0,
                                      color: AppColors.goldBrand,
                                    ),
                                  ),
                                  Text(
                                    institutionTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      color: Colors.white.withValues(alpha: 0.78),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Pengaturan Akun',
                              onPressed: _openChangePasswordScreen,
                              icon: const Icon(Icons.manage_accounts_outlined, color: Colors.white, size: 22),
                            ),
                            IconButton(
                              tooltip: 'Keluar Akun',
                              onPressed: _handleLogout,
                              icon: const Icon(Icons.logout_rounded, color: Colors.white, size: 21),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Profil Siswa dengan Avatar Berbingkai Putih
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2.5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2.2),
                              ),
                              child: SizedBox(
                                width: 58,
                                height: 58,
                                child: ClipOval(
                                  child: Container(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    alignment: Alignment.center,
                                    child: _decodedPhoto != null
                                        ? Image.memory(
                                            _decodedPhoto!,
                                            width: 58,
                                            height: 58,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => Text(
                                              initial,
                                              style: GoogleFonts.plusJakartaSans(
                                                color: Colors.white,
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          )
                                        : (_resolvedPhotoUrl.isNotEmpty
                                            ? Image.network(
                                                _resolvedPhotoUrl,
                                                width: 58,
                                                height: 58,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) => Text(
                                                  initial,
                                                  style: GoogleFonts.plusJakartaSans(
                                                    color: Colors.white,
                                                    fontSize: 22,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              )
                                            : Text(
                                                initial,
                                                style: GoogleFonts.plusJakartaSans(
                                                  color: Colors.white,
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              )),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${_greeting()} • ${className != '-' ? 'Siswa - $className' : 'Siswa'} ($_schoolType)',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'NISN : $nisn',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white.withValues(alpha: 0.78),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // ==================== SHEET PUTIH-ABU MEMBULAT ====================
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      decoration: const BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                  if (_user?.mustChangePassword == true) ...[
                    InkWell(
                      onTap: _openChangePasswordScreen,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFFCD34D)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.shield_outlined, color: Color(0xFFB45309), size: 18),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Segera Ganti Kata Sandi Default',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF92400E),
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    'Anda masih memakai sandi Tanggal Lahir. Ketuk untuk ubah.',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10.8,
                                      color: const Color(0xFFB45309),
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Text(
                                'Ubah',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Judul Section
                  Row(
                    children: [
                      Text(
                        'Modul Layanan',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: AppColors.navyIcon.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${modules.length} Aplikasi',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navyIcon,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Grid Kartu Modul Responsif (HP: 2 kolom, Tablet: 3-4 kolom, tinggi kartu tetap rapi)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final cols = w >= 840 ? 4 : (w >= 540 ? 3 : 2);
                      return Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: w >= 540 ? 880 : 380),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: modules.length,
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              mainAxisExtent: 150,
                            ),
                            itemBuilder: (_, idx) => _buildModuleCard(modules[idx]),
                          ),
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 22),
                  Center(
                    child: Text(
                      branding.copyrightText.isNotEmpty
                          ? branding.copyrightText
                          : 'Ekosistem Digital Sekolah Terpadu',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
