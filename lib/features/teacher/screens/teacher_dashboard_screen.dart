import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/widgets/siak_modern_widgets.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/system_settings_service.dart';
import '../../../core/services/library_loan_notification_service.dart';
import '../../../core/services/teacher_schedule_notification_service.dart';
import '../../auth/models/user_model.dart';
import '../../auth/screens/login_screen.dart';
import 'teacher_profile_screen.dart';
import 'teacher_academic_hub_screen.dart';
import 'teacher_schedule_screen.dart';
import 'teacher_journal_screen.dart';
import 'teacher_homeroom_screen.dart';
import 'teacher_guardian_screen.dart';
import 'teacher_extracurricular_screen.dart';
import 'teacher_account_screen.dart';
import 'teacher_library_manage_screen.dart';
import 'teacher_pkl_supervision_screen.dart';
import 'counseling/teacher_counselor_classes_screen.dart';
import 'counseling/teacher_counselor_attendance_screen.dart';
import 'counseling/teacher_counseling_discipline_screen.dart';
import 'counseling/teacher_counseling_journal_screen.dart';
import 'counseling/teacher_counseling_letters_screen.dart';
import 'counseling/teacher_counseling_career_screen.dart';

class _EcosystemAppMeta {
  final String id;
  final String name;
  final String tagline;
  final String logo;

  const _EcosystemAppMeta({
    required this.id,
    required this.name,
    required this.tagline,
    this.logo = '',
  });
}

class TeacherDashboardScreen extends StatefulWidget {
  const TeacherDashboardScreen({super.key});

  @override
  State<TeacherDashboardScreen> createState() => _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState extends State<TeacherDashboardScreen> {
  static const Map<String, _EcosystemAppMeta> _defaultApps = {
    'siak': _EcosystemAppMeta(
      id: 'siak',
      name: 'Cendekia',
      tagline: 'Akademik',
    ),
    'perpustakaan': _EcosystemAppMeta(
      id: 'perpustakaan',
      name: 'Pustaloka',
      tagline: 'E-Library',
    ),
    'pkl': _EcosystemAppMeta(
      id: 'pkl',
      name: 'Si-PKL',
      tagline: 'Vokasi & DUDI',
    ),
  };

  UserModel? _user;
  String _activeModule = 'siak'; // 'siak', 'perpustakaan', 'pkl'
  bool _isLoading = true;
  bool _isLoadingLibrary = false;
  bool _redirectingUnauthorized = false;
  String? _errorMessage;
  Map<String, dynamic>? _dashboardData;
  Map<String, dynamic>? _libraryDashboardData;

  // Data dinamis dari GET /api/ecosystem/apps (sinkron dengan AppSwitcher Web)
  Map<String, _EcosystemAppMeta> _ecosystemApps = Map<String, _EcosystemAppMeta>.from(_defaultApps);
  String _schoolType = 'SMA';
  bool _isPklMentor = false;
  bool _isExtraAdvisor = false;
  int _pendingExtraCount = 0;
  List<String> _accessibleModules = ['siak', 'perpustakaan'];
  final Map<String, Uint8List> _decodedLogos = {};

  @override
  void initState() {
    super.initState();
    _loadUserAndStats();
  }

  Future<void> _loadUserAndStats() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      final user = UserModel.fromJson(userData);
      if (!mounted) return;
      setState(() {
        _user = user;
      });
      await Future.wait([
        _fetchDashboardStats(user.id),
        _fetchEcosystemApps(user),
        _fetchLibraryDashboard(user),
        _fetchExtracurricularStatus(user.id),
        SystemSettingsService.fetchAndSync(),
      ]);
      // Sinkronkan pengingat notifikasi jadwal mengajar hanya untuk guru pengajar (bukan Guru BK)
      final resolvedType = (_dashboardData?['teacher']?['teacher_type']?.toString() ?? user.teacherType ?? '')
          .toLowerCase();
      if (resolvedType != 'guru_bk') {
        TeacherScheduleNotificationService.syncFromServer(requestPermissionIfNeeded: true);
      }
    } else {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchEcosystemApps(UserModel user) async {
    try {
      final role = user.role.isNotEmpty ? user.role : 'teacher';
      final url = ApiEndpoints.ecosystemApps(
        role: role,
        userId: user.id,
        nip: user.nip ?? user.identifier,
      );
      final res = await ApiService.get(url);
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        if (json is Map<String, dynamic>) {
          final schoolType = (json['school_type']?.toString() ?? 'SMA').toUpperCase();
          final isPklMentor = json['is_pkl_mentor'] == true;

          // Parse branding aplikasi (nama, tagline, logo)
          final parsedApps = Map<String, _EcosystemAppMeta>.from(_defaultApps);
          final rawApps = json['apps'];
          if (rawApps is Map<String, dynamic>) {
            for (final entry in rawApps.entries) {
              final key = entry.key.toLowerCase();
              final val = entry.value;
              if (val is Map<String, dynamic>) {
                final def = _defaultApps[key];
                final rawLogo = val['logo']?.toString().trim() ?? '';
                parsedApps[key] = _EcosystemAppMeta(
                  id: key,
                  name: (val['name']?.toString().trim().isNotEmpty == true)
                      ? val['name'].toString().trim()
                      : (def?.name ?? key.toUpperCase()),
                  tagline: (val['tagline']?.toString().trim().isNotEmpty == true)
                      ? val['tagline'].toString().trim()
                      : (def?.tagline ?? ''),
                  logo: rawLogo,
                );
                if (rawLogo.startsWith('data:image')) {
                  _cacheBase64Logo(key, rawLogo);
                }
              }
            }
          }

          // Tentukan modul yang boleh diakses guru pada mobile:
          // Sesuai Web AppSwitcher: Guru selalu punya akses SIAK & Perpustakaan;
          // PKL hanya muncul bila sekolah SMK dan guru merupakan pembimbing PKL.
          final modules = <String>['siak', 'perpustakaan'];
          final apiModules = (json['accessible_modules'] is List)
              ? (json['accessible_modules'] as List).map((e) => e.toString().toLowerCase()).toList()
              : <String>[];
          if (schoolType == 'SMK' && (isPklMentor || apiModules.contains('pkl'))) {
            modules.add('pkl');
          }

          if (!mounted) return;
          setState(() {
            _schoolType = schoolType;
            _isPklMentor = isPklMentor;
            _ecosystemApps = parsedApps;
            _accessibleModules = modules;
            if (!_accessibleModules.contains(_activeModule)) {
              _activeModule = 'siak';
            }
          });
        }
      }
    } catch (_) {
      // Tetap gunakan default ['siak', 'perpustakaan'] agar Perpustakaan selalu tersedia untuk guru
    }
  }

  void _cacheBase64Logo(String key, String dataUri) {
    try {
      final commaIdx = dataUri.indexOf(',');
      if (commaIdx == -1) return;
      final b64 = dataUri.substring(commaIdx + 1).replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(b64);
      if (bytes.isNotEmpty) {
        _decodedLogos[key] = bytes;
      }
    } catch (_) {
      _decodedLogos.remove(key);
    }
  }

  Future<void> _fetchDashboardStats(String teacherId) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await ApiService.get(ApiEndpoints.teacherDashboardStats(teacherId));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['success'] == true) {
          setState(() {
            _dashboardData = data;
          });
        }
      } else if (res.statusCode == 401) {
        if (!_redirectingUnauthorized) {
          _redirectingUnauthorized = true;
          await StorageService.clearAuth();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                backgroundColor: AppColors.warning,
                content: Text('Sesi login Anda telah berakhir. Silakan login kembali.'),
              ),
            );
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
              (route) => false,
            );
          }
        }
      } else {
        setState(() {
          _errorMessage = 'Gagal memuat statistik guru (Status: ${res.statusCode}).';
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal terhubung ke backend ($e).';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _fetchExtracurricularStatus(String teacherId) async {
    try {
      final res = await ApiService.get(ApiEndpoints.teacherExtracurricularStatus(teacherId));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && mounted) {
          setState(() {
            _isExtraAdvisor = data['is_advisor'] == true;
            _pendingExtraCount = int.tryParse('${data['total_pending'] ?? 0}') ?? 0;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isExtraAdvisor = false;
          _pendingExtraCount = 0;
        });
      }
    }
  }

  Future<void> _fetchLibraryDashboard(UserModel user) async {
    if (mounted) setState(() => _isLoadingLibrary = true);
    try {
      final url = ApiEndpoints.libraryTeacherDashboard(
        teacherId: user.id,
        identifier: user.nip ?? user.identifier,
      );
      final res = await ApiService.get(url);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          if (mounted) setState(() => _libraryDashboardData = data);
          final loans = (data['active_loans'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          LibraryLoanNotificationService.syncWithLoans(loans);
        }
      }
    } catch (_) {
      // Abaikan diam-diam saat dashboard utama sedang dimuat; halaman perpustakaan tetap bisa diakses
    } finally {
      if (mounted) setState(() => _isLoadingLibrary = false);
    }
  }

  _EcosystemAppMeta _appMeta(String id) {
    final fromEcosystem = _ecosystemApps[id];
    if (id == 'siak') {
      final sys = SystemSettingsService.current;
      final ecoName = fromEcosystem?.name ?? '';
      final ecoLogo = fromEcosystem?.logo ?? '';
      return _EcosystemAppMeta(
        id: 'siak',
        name: sys.systemName.isNotEmpty ? sys.systemName : (ecoName.isNotEmpty ? ecoName : 'Cendekia'),
        tagline: fromEcosystem?.tagline.isNotEmpty == true ? fromEcosystem!.tagline : 'Akademik',
        logo: sys.systemLogo.isNotEmpty ? sys.systemLogo : ecoLogo,
      );
    }
    return fromEcosystem ?? _defaultApps[id] ?? _EcosystemAppMeta(id: id, name: id.toUpperCase(), tagline: '');
  }

  bool _isValidRemoteLogo(String logo) {
    if (logo.isEmpty) return false;
    if (logo == '/logo.png' || logo == '/favicon.ico') return false;
    return logo.startsWith('http://') ||
        logo.startsWith('https://') ||
        logo.startsWith('/static/') ||
        logo.startsWith('/uploads/');
  }

  Widget _buildAppLogoBox({
    required String appId,
    required IconData fallbackIcon,
    required Color accentColor,
    required Color fallbackBg,
    double size = 50,
    double iconSize = 24,
    double radius = 14,
  }) {
    final app = _appMeta(appId);
    final rawLogo = app.logo.trim();

    Widget fallbackWidget() {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: fallbackBg,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(fallbackIcon, color: accentColor, size: iconSize),
      );
    }

    if (rawLogo.startsWith('data:image')) {
      if (!_decodedLogos.containsKey(appId)) {
        _cacheBase64Logo(appId, rawLogo);
      }
      final cachedBytes = _decodedLogos[appId];
      if (cachedBytes != null) {
        return Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size <= 40 ? 4 : 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: AppColors.border),
          ),
          child: Image.memory(
            cachedBytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(fallbackIcon, color: accentColor, size: iconSize),
          ),
        );
      }
    }

    if (_isValidRemoteLogo(rawLogo)) {
      final resolvedUrl = ApiEndpoints.resolveMediaUrl(rawLogo);
      if (resolvedUrl.isNotEmpty) {
        return Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size <= 40 ? 4 : 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: AppColors.border),
          ),
          child: Image.network(
            resolvedUrl,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(fallbackIcon, color: accentColor, size: iconSize),
          ),
        );
      }
    }

    return fallbackWidget();
  }

  void _showModuleSwitcherSheet() {
    final visibleModules = <String>['siak', 'perpustakaan'];
    if (_schoolType == 'SMK' && _isPklMentor && _accessibleModules.contains('pkl')) {
      visibleModules.add('pkl');
    }

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 440,
            maxHeight: MediaQuery.of(ctx).size.height * 0.80,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Persis Gaya Web AppSwitcher (Google Workspace Style)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'EKOSISTEM APLIKASI SEKOLAH',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pilih modul sistem untuk berpindah',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Text(
                        'SSO Terhubung',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF047857),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => Navigator.pop(ctx),
                      borderRadius: BorderRadius.circular(20),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.close_rounded, size: 20, color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 14),

                // Grid Kartu Aplikasi (2 Kolom seperti Google Workspace / Web AppSwitcher)
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.92,
                  children: visibleModules.map((moduleId) {
                    if (moduleId == 'perpustakaan') {
                      final app = _appMeta('perpustakaan');
                      return _buildAppSwitcherCard(
                        id: 'perpustakaan',
                        name: app.name,
                        tagline: app.tagline.isNotEmpty ? app.tagline : 'E-Library',
                        fallbackIcon: Icons.local_library_rounded,
                        accentColor: const Color(0xFFB45309),
                        softBg: const Color(0xFFFFFBEB),
                        borderColor: const Color(0xFFFDE68A),
                        ctx: ctx,
                      );
                    }
                    if (moduleId == 'pkl') {
                      final app = _appMeta('pkl');
                      return _buildAppSwitcherCard(
                        id: 'pkl',
                        name: app.name,
                        tagline: app.tagline.isNotEmpty ? app.tagline : 'Vokasi & DUDI',
                        fallbackIcon: Icons.business_center_rounded,
                        accentColor: const Color(0xFF1B3B6F),
                        softBg: const Color(0xFFEEF2F8),
                        borderColor: const Color(0xFFD3DCEB),
                        ctx: ctx,
                      );
                    }
                    final app = _appMeta('siak');
                    return _buildAppSwitcherCard(
                      id: 'siak',
                      name: app.name,
                      tagline: app.tagline.isNotEmpty ? app.tagline : 'Akademik',
                      fallbackIcon: Icons.school_rounded,
                      accentColor: const Color(0xFF1B3B6F),
                      softBg: const Color(0xFFEFF6FF),
                      borderColor: const Color(0xFFBFDBFE),
                      ctx: ctx,
                    );
                  }).toList(),
                ),

                const SizedBox(height: 14),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 10),

                // Footer Informasi SSO Guru
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F5F9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.verified_user_rounded, size: 15, color: AppColors.primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Akses Guru otomatis terhubung ke ${_appMeta('siak').name} & ${_appMeta('perpustakaan').name}${visibleModules.contains('pkl') ? ' serta ${_appMeta('pkl').name}' : ''}.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAppSwitcherCard({
    required String id,
    required String name,
    required String tagline,
    required IconData fallbackIcon,
    required Color accentColor,
    required Color softBg,
    required Color borderColor,
    required BuildContext ctx,
  }) {
    final isCurrent = _activeModule == id;
    return Material(
      color: isCurrent ? softBg : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: () {
          Navigator.pop(ctx);
          if (_activeModule != id) {
            setState(() => _activeModule = id);
            if (id == 'perpustakaan' && _user != null && _libraryDashboardData == null) {
              _fetchLibraryDashboard(_user!);
            }
          }
        },
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isCurrent ? borderColor : AppColors.border,
              width: isCurrent ? 1.8 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildAppLogoBox(
                appId: id,
                fallbackIcon: fallbackIcon,
                accentColor: accentColor,
                fallbackBg: softBg,
                size: 52,
                iconSize: 25,
                radius: 14,
              ),
              const SizedBox(height: 10),
              Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: isCurrent ? accentColor : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                tagline,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              if (isCurrent)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_rounded, size: 12, color: accentColor),
                      const SizedBox(width: 4),
                      Text(
                        'Aktif',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: accentColor,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Buka',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Konfirmasi Keluar'),
        content: const Text('Apakah Anda yakin ingin keluar dari akun Guru ini?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await StorageService.clearAuth();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  String _formatDateId(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return '-';
    final parts = isoDate.split('T').first.split('-');
    if (parts.length != 3) return isoDate;
    const months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final m = int.tryParse(parts[1]) ?? 0;
    final monthName = (m >= 1 && m <= 12) ? months[m] : parts[1];
    return '${parts[2]} $monthName ${parts[0]}';
  }

  Widget _buildPerpustakaanBody({
    required String teacherName,
    required String teacherNip,
    required String photoUrl,
  }) {
    final libApp = _appMeta('perpustakaan');
    final siakApp = _appMeta('siak');
    final libStats = _libraryDashboardData?['stats'] as Map<String, dynamic>?;
    final activeLoans = (_libraryDashboardData?['active_loans'] as List<dynamic>?) ?? [];
    final activeCount = libStats?['active_loans_count'] ?? activeLoans.length;
    final totalLoans = libStats?['total_loans'] ?? activeLoans.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 2 KPI Ringkas Perpustakaan Guru (selaras tampilan Siswa)
        if (_isLoadingLibrary && _libraryDashboardData == null)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
        else
          Row(
            children: [
              Expanded(
                child: SiakKpiMetricCard(
                  label: 'Bahan Ajar',
                  value: '$activeCount',
                  subLabel: 'Buku aktif • Tempo fleksibel',
                  cornerIcon: Icons.menu_book_rounded,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TeacherLibraryManageScreen(initialTab: 1)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SiakKpiMetricCard(
                  label: 'Total Pinjam',
                  value: '$totalLoans',
                  subLabel: 'Transaksi perpustakaan',
                  cornerIcon: Icons.history_rounded,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TeacherLibraryManageScreen(initialTab: 2)),
                  ),
                ),
              ),
            ],
          ),

        // Preview Buku Bahan Ajar Aktif Guru (jika ada)
        if (activeLoans.isNotEmpty) ...[
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.auto_stories_rounded, size: 18, color: Color(0xFFB45309)),
                        const SizedBox(width: 8),
                        Text(
                          'Buku Bahan Ajar Aktif',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const TeacherLibraryManageScreen(initialTab: 1)),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFB45309),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('Lihat Semua', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...activeLoans.take(3).map((item) {
                  final loan = item as Map<String, dynamic>;
                  final title = loan['book_title']?.toString() ?? 'Buku Perpustakaan';
                  final barcode = loan['barcode']?.toString() ?? '-';
                  final loanDate = _formatDateId(loan['loan_date']?.toString());
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFB45309).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.book_rounded, color: Color(0xFFB45309), size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: AppColors.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Kode: $barcode • Pinjam: $loanDate',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'Dipinjam',
                              style: TextStyle(
                                color: Color(0xFF047857),
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],

        const SizedBox(height: 22),

        // Menu Portal Guru Perpustakaan (Sinkron 100% dengan Sidebar Web Pustaloka)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Layanan ${libApp.name} (Portal Guru)',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: AppColors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _activeModule = 'siak'),
              icon: const Icon(Icons.arrow_back_rounded, size: 14),
              label: Text('Ke ${siakApp.name}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossCount = constraints.maxWidth >= 600 ? 4 : 3;
            return GridView.count(
              crossAxisCount: crossCount,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.92,
              children: [
                SiakTwoToneMenuTile(
                  label: 'Cari Buku',
                  icon: Icons.search_rounded,
                  primaryColor: const Color(0xFF78350F),
                  badgeColor: const Color(0xFFD97706),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TeacherLibraryManageScreen(initialTab: 0)),
                  ),
                ),
                SiakTwoToneMenuTile(
                  label: 'Bahan Ajar',
                  icon: Icons.menu_book_rounded,
                  primaryColor: const Color(0xFF78350F),
                  badgeColor: const Color(0xFFD97706),
                  badgeText: activeCount > 0 ? '$activeCount' : null,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TeacherLibraryManageScreen(initialTab: 1)),
                  ),
                ),
                SiakTwoToneMenuTile(
                  label: 'Riwayat Pinjam',
                  icon: Icons.history_rounded,
                  primaryColor: const Color(0xFF78350F),
                  badgeColor: const Color(0xFF0284C7),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TeacherLibraryManageScreen(initialTab: 2)),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final teacherMap = _dashboardData?['teacher'] as Map<String, dynamic>?;
    final homeroomMap = _dashboardData?['homeroom'] as Map<String, dynamic>?;
    final counselorMap = _dashboardData?['counselor'] as Map<String, dynamic>?;
    final statsMap = _dashboardData?['stats'] as Map<String, dynamic>?;
    final todayMap = _dashboardData?['today'] as Map<String, dynamic>?;
    final academicYearLabel = _dashboardData?['academic_year'] ?? 'Tahun Ajaran Aktif';

    final name = teacherMap?['name'] ?? _user?.name ?? 'Bpk/Ibu Guru';
    final nip = teacherMap?['nip'] ?? _user?.nip ?? _user?.identifier ?? '-';
    final rawPhoto = teacherMap?['photo']?.toString() ?? _user?.photo;
    final photoUrl = ApiEndpoints.resolveMediaUrl(rawPhoto);
    final teacherType = (teacherMap?['teacher_type']?.toString() ?? _user?.teacherType ?? 'guru_mapel').toLowerCase();
    final isCounselor = teacherType == 'guru_bk' || counselorMap?['is_counselor'] == true;
    final isHomeroom = homeroomMap?['is_homeroom'] == true || _user?.isHomeroom == true;
    final homeroomClassName = homeroomMap?['class_name'] ?? '';

    final counselorClasses = (counselorMap?['classes'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final counselorTotalClasses = counselorMap?['total_classes'] ?? counselorClasses.length;
    final counselorTotalStudents = counselorMap?['total_students'] ?? 0;

    final totalJp = statsMap?['total_jp'] ?? 0;
    final totalClasses = statsMap?['total_classes'] ?? 0;
    final totalStudentsTaught = statsMap?['total_students_taught'] ?? 0;

    final todayLessons = (todayMap?['lessons'] as List<dynamic>?) ?? [];
    final todayDayName = todayMap?['day_name'] ?? 'Hari Ini';

    final isPerpus = _activeModule == 'perpustakaan';
    final isPkl = _activeModule == 'pkl';
    // SIAK memakai Deep Navy (#103057), Perpustakaan Warm Brown, PKL Indigo (selaras tampilan Siswa)
    final headerColor = isPerpus
        ? const Color(0xFF78350F)
        : isPkl
            ? const Color(0xFF312E81)
            : AppColors.primary;
    final hasRemotePhoto = photoUrl.isNotEmpty && !photoUrl.startsWith('data:image');
    final teacherNameStr = name.toString();
    final initial = teacherNameStr.trim().isNotEmpty ? teacherNameStr.trim()[0].toUpperCase() : 'G';
    final roleSummary = isCounselor
        ? (isHomeroom ? 'Guru BK • Wali $homeroomClassName' : 'Guru Bimbingan Konseling')
        : (isHomeroom
            ? 'Wali Kelas $homeroomClassName • ${teacherType == 'guru_kelas' ? 'Guru Kelas' : 'Guru Mapel'}'
            : (teacherType == 'guru_kelas' ? 'Guru Kelas' : 'Guru Mata Pelajaran'));

    return ValueListenableBuilder<SystemBranding>(
      valueListenable: SystemSettingsService.brandingNotifier,
      builder: (context, _, __) {
        final currentApp = _appMeta(_activeModule);
        final headerWordmark = isPerpus
            ? currentApp.name.toUpperCase()
            : isPkl
                ? currentApp.name.toUpperCase()
                : 'SIAK';

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
          child: Scaffold(
            backgroundColor: headerColor,
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // ==================== HEADER DEEP NAVY (SELARAS SISWA) ====================
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 12, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                headerWordmark,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.0,
                                  color: AppColors.goldBrand,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Pindah Aplikasi / Ekosistem',
                              onPressed: _showModuleSwitcherSheet,
                              icon: const Icon(Icons.grid_view_rounded, color: Colors.white, size: 22),
                            ),
                            IconButton(
                              tooltip: 'Keluar dari Akun',
                              onPressed: _handleLogout,
                              icon: const Icon(Icons.logout_rounded, color: Colors.white, size: 21),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Baris Profil Guru di Header (ketuk untuk membuka Data Diri Pendidik)
                        InkWell(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const TeacherProfileScreen()),
                          ),
                          borderRadius: BorderRadius.circular(14),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(2.5),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2.2),
                                ),
                                child: CircleAvatar(
                                  radius: 30,
                                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                                  backgroundImage: hasRemotePhoto ? NetworkImage(photoUrl) : null,
                                  onBackgroundImageError: hasRemotePhoto ? (_, __) {} : null,
                                  child: !hasRemotePhoto
                                      ? Text(
                                          initial,
                                          style: GoogleFonts.plusJakartaSans(
                                            color: Colors.white,
                                            fontSize: 21,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      teacherNameStr,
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
                                      '$roleSummary • $academicYearLabel',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: Colors.white.withValues(alpha: 0.86),
                                        fontSize: 12.2,
                                        fontWeight: FontWeight.w500,
                                        height: 1.3,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'NIP : $nip',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: Colors.white.withValues(alpha: 0.78),
                                        fontSize: 11.8,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                                ),
                                child: const Icon(Icons.badge_outlined, color: Colors.white, size: 18),
                              ),
                            ],
                          ),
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
                      child: RefreshIndicator(
                        onRefresh: () async {
                          if (_user != null) {
                            await Future.wait([
                              _fetchDashboardStats(_user!.id),
                              _fetchEcosystemApps(_user!),
                              _fetchLibraryDashboard(_user!),
                              _fetchExtracurricularStatus(_user!.id),
                              SystemSettingsService.fetchAndSync(),
                            ]);
                          }
                        },
                        color: AppColors.primary,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isPerpus) ...[
                                _buildPerpustakaanBody(
                                  teacherName: teacherNameStr,
                                  teacherNip: nip.toString(),
                                  photoUrl: photoUrl,
                                ),
                              ] else if (isPkl) ...[
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Layanan Pembimbing PKL',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => setState(() => _activeModule = 'siak'),
                                      icon: const Icon(Icons.arrow_back_rounded, size: 14),
                                      label: Text('Ke ${_appMeta('siak').name}', style: const TextStyle(fontSize: 12)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final w = constraints.maxWidth;
                                    final cols = w >= 880 ? 6 : (w >= 560 ? 4 : 3);
                                    return GridView(
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: cols,
                                        mainAxisSpacing: 12,
                                        crossAxisSpacing: 12,
                                        mainAxisExtent: 112,
                                      ),
                                      children: [
                                        SiakTwoToneMenuTile(
                                          label: 'Validasi\nLogbook',
                                          icon: Icons.check_circle_outline_rounded,
                                          badgeIcon: Icons.fact_check_rounded,
                                          onTap: () => Navigator.push(
                                            context,
                                            MaterialPageRoute(builder: (_) => const TeacherPklSupervisionScreen()),
                                          ),
                                        ),
                                        SiakTwoToneMenuTile(
                                          label: 'Monitoring\nDUDI',
                                          icon: Icons.location_city_rounded,
                                          badgeIcon: Icons.business_center_rounded,
                                          onTap: () => Navigator.push(
                                            context,
                                            MaterialPageRoute(builder: (_) => const TeacherPklSupervisionScreen()),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ] else ...[
                                if (_errorMessage != null) ...[
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppColors.danger.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.info_outline, color: AppColors.danger, size: 20),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            _errorMessage!,
                                            style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.danger),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],

                                // 1. DUA KARTU KPI BESAR BERDAMPINGAN (SELARAS SISWA)
                                if (_isLoading && _dashboardData == null)
                                  const Center(
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(vertical: 20),
                                      child: CircularProgressIndicator(color: AppColors.primary),
                                    ),
                                  )
                                else ...[
                                  if (isCounselor)
                                    Row(
                                      children: [
                                        Expanded(
                                          child: SiakKpiMetricCard(
                                            label: 'Kelas Binaan',
                                            value: '$counselorTotalClasses',
                                            subLabel: 'Rombel binaan BK',
                                            cornerIcon: Icons.groups_rounded,
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherCounselorClassesScreen()),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: SiakKpiMetricCard(
                                            label: 'Siswa Binaan',
                                            value: '$counselorTotalStudents',
                                            subLabel: 'Layanan BK aktif',
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherCounselorClassesScreen()),
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                  else
                                    Row(
                                      children: [
                                        Expanded(
                                          child: SiakKpiMetricCard(
                                            label: 'Beban Mengajar',
                                            value: '$totalJp JP',
                                            subLabel: '$totalClasses kelas diampu',
                                            cornerIcon: Icons.bar_chart_rounded,
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherScheduleScreen()),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: SiakKpiMetricCard(
                                            label: 'Siswa Diajar',
                                            value: '$totalStudentsTaught',
                                            subLabel: '${todayLessons.length} jadwal hari ini',
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherAcademicHubScreen()),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  const SizedBox(height: 16),

                                  // 2. GRID MENU LAYANAN TWO-TONE (RESPONSIF HP & TABLET, SELARAS SISWA)
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      final w = constraints.maxWidth;
                                      final cols = w >= 880 ? 6 : (w >= 560 ? 4 : 3);
                                      return GridView(
                                        shrinkWrap: true,
                                        physics: const NeverScrollableScrollPhysics(),
                                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: cols,
                                          mainAxisSpacing: 12,
                                          crossAxisSpacing: 12,
                                          mainAxisExtent: 112,
                                        ),
                                        children: [
                                          SiakTwoToneMenuTile(
                                            label: 'Data Diri',
                                            icon: Icons.badge_outlined,
                                            badgeIcon: Icons.person_rounded,
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherProfileScreen()),
                                            ),
                                          ),
                                          if (isCounselor) ...[
                                            SiakTwoToneMenuTile(
                                              label: 'Kelas\nBinaan',
                                              icon: Icons.groups_rounded,
                                              badgeText: '$counselorTotalClasses',
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherCounselorClassesScreen()),
                                              ),
                                            ),
                                            SiakTwoToneMenuTile(
                                              label: 'Rekap\nKehadiran',
                                              icon: Icons.fact_check_rounded,
                                              badgeIcon: Icons.check_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherCounselorAttendanceScreen()),
                                              ),
                                            ),
                                            SiakTwoToneMenuTile(
                                              label: 'Kedisiplinan',
                                              icon: Icons.gavel_rounded,
                                              badgeIcon: Icons.warning_amber_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherCounselingDisciplineScreen()),
                                              ),
                                            ),
                                            SiakTwoToneMenuTile(
                                              label: 'Jurnal\nKonseling',
                                              icon: Icons.forum_rounded,
                                              badgeIcon: Icons.edit_note_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherCounselingJournalScreen()),
                                              ),
                                            ),
                                            SiakTwoToneMenuTile(
                                              label: 'Kelola\nSurat BK',
                                              icon: Icons.mail_outline_rounded,
                                              badgeIcon: Icons.description_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherCounselingLettersScreen()),
                                              ),
                                            ),
                                            SiakTwoToneMenuTile(
                                              label: 'Bimbingan\nKarir',
                                              icon: Icons.explore_rounded,
                                              badgeIcon: Icons.school_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherCounselingCareerScreen()),
                                              ),
                                            ),
                                          ] else ...[
                                            SiakTwoToneMenuTile(
                                              label: 'Jadwal\nMengajar',
                                              icon: Icons.calendar_month_rounded,
                                              badgeIcon: Icons.schedule_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherScheduleScreen()),
                                              ),
                                            ),
                                            SiakTwoToneMenuTile(
                                              label: 'Jurnal\nMengajar',
                                              icon: Icons.edit_calendar_rounded,
                                              badgeIcon: Icons.menu_book_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherJournalScreen()),
                                              ),
                                            ),
                                            SiakTwoToneMenuTile(
                                              label: 'Akademik\n& Nilai',
                                              icon: Icons.school_rounded,
                                              badgeIcon: Icons.fact_check_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherAcademicHubScreen()),
                                              ),
                                            ),
                                          ],
                                          if (isHomeroom)
                                            SiakTwoToneMenuTile(
                                              label: 'Wali Kelas',
                                              icon: Icons.supervisor_account_rounded,
                                              badgeText: homeroomClassName.toString().isNotEmpty ? homeroomClassName.toString() : null,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherHomeroomScreen()),
                                              ),
                                            ),
                                          SiakTwoToneMenuTile(
                                            label: 'Guru Wali',
                                            icon: Icons.family_restroom_rounded,
                                            badgeIcon: Icons.groups_rounded,
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherGuardianScreen()),
                                            ),
                                          ),
                                          if (_isExtraAdvisor)
                                            SiakTwoToneMenuTile(
                                              label: 'Ekskul',
                                              icon: Icons.military_tech_rounded,
                                              badgeText: _pendingExtraCount > 0 ? '$_pendingExtraCount' : null,
                                              badgeIcon: _pendingExtraCount > 0 ? null : Icons.star_rounded,
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherExtracurricularScreen()),
                                              ),
                                            ),
                                          SiakTwoToneMenuTile(
                                            label: 'Pengaturan\nAkun',
                                            icon: Icons.shield_outlined,
                                            badgeIcon: Icons.settings_rounded,
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherAccountScreen()),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 22),

                                  // 3. JADWAL MENGAJAR HARI INI / KELAS BINAAN BK (SELARAS SISWA)
                                  if (isCounselor) ...[
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Kelas Binaan BK',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16.5,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () => Navigator.push(
                                            context,
                                            MaterialPageRoute(builder: (_) => const TeacherCounselorClassesScreen()),
                                          ),
                                          style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 6),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          child: Text(
                                            'Lihat Semua ›',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    if (counselorClasses.isEmpty)
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(color: AppColors.border),
                                        ),
                                        child: Text(
                                          'Belum ada kelas binaan yang ditugaskan pada semester ini.',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                                        ),
                                      )
                                    else
                                      Column(
                                        children: counselorClasses.asMap().entries.map((entry) {
                                          final idx = entry.key;
                                          final cls = entry.value;
                                          final cId = int.tryParse('${cls['class_id'] ?? ''}');
                                          final cName = cls['class_name']?.toString() ?? '-';
                                          final cCount = cls['total_students'] ?? 0;
                                          final cGrade = cls['grade'] ?? '-';
                                          return SiakScheduleAccentCard(
                                            title: 'Kelas $cName',
                                            subtitle: 'Tingkat $cGrade • Bimbingan Konseling',
                                            timeRange: '$cCount Siswa',
                                            accentColor: idx.isEven ? AppColors.primary : AppColors.accent,
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => TeacherCounselorClassesScreen(initialClassId: cId),
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                  ] else ...[
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Jadwal Hari Ini ($todayDayName)',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16.5,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            TextButton(
                                              onPressed: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherJournalScreen()),
                                              ),
                                              style: TextButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                                minimumSize: Size.zero,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              ),
                                              child: Text(
                                                'Isi Jurnal',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ),
                                            TextButton(
                                              onPressed: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(builder: (_) => const TeacherScheduleScreen()),
                                              ),
                                              style: TextButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                                minimumSize: Size.zero,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              ),
                                              child: Text(
                                                'Semua ›',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    if (todayLessons.isEmpty)
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(color: AppColors.border),
                                        ),
                                        child: Text(
                                          'Tidak ada jadwal tatap muka di kelas untuk hari $todayDayName.',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                                        ),
                                      )
                                    else
                                      Column(
                                        children: todayLessons.asMap().entries.map((entry) {
                                          final idx = entry.key;
                                          final l = entry.value;
                                          final sub = l['subject_name']?.toString() ?? l['name']?.toString() ?? 'Mapel';
                                          final cls = l['class_name']?.toString() ?? '-';
                                          final st = l['start_time']?.toString() ?? '-';
                                          final et = l['end_time']?.toString() ?? '-';
                                          return SiakScheduleAccentCard(
                                            title: sub,
                                            subtitle: 'Kelas $cls',
                                            timeRange: '$st - $et',
                                            accentColor: idx.isEven ? AppColors.primary : AppColors.accent,
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => const TeacherJournalScreen()),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                  ],
                                ],
                              ],
                            ],
                          ),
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
