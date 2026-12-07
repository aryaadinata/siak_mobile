import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/ecosystem_cache_service.dart';
import '../../../core/services/library_loan_notification_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/system_settings_service.dart';
import '../../../core/widgets/siak_modern_widgets.dart';
import '../../auth/models/user_model.dart';
import '../../auth/screens/login_screen.dart';
import '../../cbt/screens/cbt_home_screen.dart';
import '../../cbt/services/cbt_api_service.dart';
import '../widgets/student_card_dialog.dart';
import 'student_profile_screen.dart';
import 'student_family_screen.dart';
import 'student_skl_screen.dart';
import 'student_tracer_study_screen.dart';
import 'student_schedule_screen.dart';
import 'student_behavior_screen.dart';
import 'student_career_screen.dart';
import 'student_extracurricular_screen.dart';
import 'student_account_screen.dart';
import 'student_finance_screen.dart';
import 'student_library_screen.dart';
import 'student_pkl_screen.dart';

class _StudentAppMeta {
  final String id;
  final String name;
  final String tagline;
  final String logo;

  const _StudentAppMeta({
    required this.id,
    required this.name,
    required this.tagline,
    this.logo = '',
  });
}

class StudentDashboardScreen extends StatefulWidget {
  final String initialModule;

  const StudentDashboardScreen({
    super.key,
    this.initialModule = 'siak',
  });

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen> {
  static const Map<String, _StudentAppMeta> _defaultApps = {
    'siak': _StudentAppMeta(id: 'siak', name: 'Cendekia', tagline: 'Portal Siswa'),
    'cbt': _StudentAppMeta(id: 'cbt', name: 'CBT Ujian', tagline: 'Ujian Mandiri'),
    'keuangan': _StudentAppMeta(id: 'keuangan', name: 'Sipanda', tagline: 'SPP & Keuangan'),
    'perpustakaan': _StudentAppMeta(id: 'perpustakaan', name: 'Pustaloka', tagline: 'E-Library'),
    'pkl': _StudentAppMeta(id: 'pkl', name: 'Si-PKL', tagline: 'Vokasi & DUDI'),
  };

  UserModel? _user;
  int? _activeYearId;
  String _activeModule = 'siak'; // 'siak', 'keuangan', 'perpustakaan', 'pkl'
  bool _isLoading = true;
  bool _isLoadingFinance = false;
  bool _isLoadingLibrary = false;
  bool _redirectingUnauthorized = false;
  final GlobalKey _notifBtnKey = GlobalKey();
  Set<String> _readAnnouncementKeys = <String>{};
  Set<String> _dismissedAnnouncementKeys = <String>{};
  String? _errorMessage;

  Map<String, dynamic>? _dashboardData;
  Map<String, dynamic>? _financeData;
  Map<String, dynamic>? _libraryData;
  bool _isGraduated = false;
  bool _hasGraduationDecision = false;

  // Ekosistem & AppSwitcher (Sinkron dengan AppSwitcher.tsx Web untuk Role Siswa)
  Map<String, _StudentAppMeta> _ecosystemApps = Map<String, _StudentAppMeta>.from(_defaultApps);
  String _schoolType = 'SMA';
  bool _isPklStudent = false;
  final Map<String, Uint8List> _decodedLogos = {};

  @override
  void initState() {
    super.initState();
    _activeModule = widget.initialModule;
    _loadInitialData();
  }

  void _applyEcosystemJson(Map<String, dynamic> json) {
    final schoolType = (json['school_type']?.toString() ?? 'SMA').toUpperCase();
    final isPklStudent = json['is_pkl_student'] == true;
    final parsedApps = Map<String, _StudentAppMeta>.from(_defaultApps);
    final rawApps = json['apps'];
    if (rawApps is Map) {
      for (final entry in rawApps.entries) {
        final key = entry.key.toString().toLowerCase();
        final val = entry.value;
        if (val is Map) {
          final def = _defaultApps[key];
          final rawLogo = val['logo']?.toString().trim() ?? '';
          parsedApps[key] = _StudentAppMeta(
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
    if (mounted) {
      setState(() {
        _schoolType = schoolType;
        _isPklStudent = isPklStudent;
        _ecosystemApps = parsedApps;
        if (_activeModule == 'pkl' && !(schoolType == 'SMK' && isPklStudent)) {
          _activeModule = 'siak';
        }
      });
    }
  }

  Future<void> _loadInitialData() async {
    final userData = await StorageService.getUser();
    if (userData == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    final user = UserModel.fromJson(userData);
    final readKeys = await StorageService.getReadAnnouncementKeys(user.id);
    final dismissedKeys = await StorageService.getDismissedAnnouncementKeys(user.id);
    if (mounted) {
      setState(() {
        _user = user;
        _readAnnouncementKeys = readKeys;
        _dismissedAnnouncementKeys = dismissedKeys;
      });
    }

    // Muat cache ekosistem lebih dulu agar UI instan
    final cachedEco = await StorageService.getEcosystemCache();
    if (cachedEco != null) {
      _applyEcosystemJson(cachedEco);
    }

    if (_activeModule == 'siak' || _activeModule == 'keuangan') {
      try {
        final yrRes = await ApiService.get(ApiEndpoints.activeAcademicYear);
        if (yrRes.statusCode == 200) {
          final yrJson = jsonDecode(yrRes.body);
          if (yrJson is Map<String, dynamic>) {
            _activeYearId = int.tryParse('${yrJson['id'] ?? yrJson['data']?['id'] ?? ''}');
          }
        }
      } catch (_) {}
    }

    // Lazy-load: hanya muat endpoint milik modul yang sedang dibuka
    final tasks = <Future<void>>[
      _fetchEcosystemApps(user),
      SystemSettingsService.fetchAndSync(),
    ];
    if (_activeModule == 'siak') {
      tasks.add(_fetchDashboardStats(user));
      tasks.add(_fetchGraduationStatus(user));
    } else if (_activeModule == 'keuangan') {
      if (mounted) setState(() => _isLoading = false);
      tasks.add(_fetchFinanceSummary(user));
    } else if (_activeModule == 'perpustakaan') {
      if (mounted) setState(() => _isLoading = false);
      tasks.add(_fetchLibrarySummary(user));
    } else {
      if (mounted) setState(() => _isLoading = false);
    }

    await Future.wait(tasks);
  }

  Future<void> _fetchDashboardStats(UserModel user) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentDashboardStats(user.id, academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true) {
          if (mounted) setState(() => _dashboardData = decoded);
        } else {
          if (mounted) setState(() => _errorMessage = decoded['error']?.toString() ?? 'Gagal memuat dashboard siswa.');
        }
      } else if (res.statusCode == 401) {
        await _handleUnauthorizedSession();
      } else {
        if (mounted) setState(() => _errorMessage = 'Gagal memuat dashboard siswa (Status: ${res.statusCode}).');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Gagal terhubung ke server ($e).');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchEcosystemApps(UserModel user) async {
    try {
      final enriched = await EcosystemCacheService.fetchAndCacheForStudent(user);
      if (enriched != null) {
        _applyEcosystemJson(enriched);
      }
    } catch (_) {}
  }

  bool _isOfficiallyGraduated(Map<String, dynamic> decoded) {
    if (decoded['success'] != true || decoded['is_graduated'] != true) {
      return false;
    }
    final data = decoded['data'];
    if (data is Map<String, dynamic>) {
      final gradStatus = (decoded['graduation_status']?.toString() ?? data['graduation_status']?.toString() ?? '').trim().toUpperCase();
      if (gradStatus.isNotEmpty) {
        return gradStatus == 'LULUS';
      }
      final studentStatus = (data['student_status']?.toString() ?? '').trim().toLowerCase();
      return studentStatus == 'lulus' || studentStatus == 'alumni';
    }
    return false;
  }

  bool _hasOfficialGraduationDecision(Map<String, dynamic> decoded) {
    if (decoded['success'] != true) return false;
    if (decoded['has_graduation_decision'] == true) return true;
    if (_isOfficiallyGraduated(decoded)) return true;
    final data = decoded['data'];
    final gradStatus = (decoded['graduation_status']?.toString() ??
            (data is Map<String, dynamic> ? data['graduation_status']?.toString() : null) ??
            '')
        .trim()
        .toUpperCase();
    return gradStatus == 'LULUS' || gradStatus == 'TIDAK LULUS' || gradStatus == 'DITUNDA';
  }

  Future<void> _fetchGraduationStatus(UserModel user) async {
    if (user.id.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _isGraduated = false;
          _hasGraduationDecision = false;
        });
      }
      return;
    }
    try {
      final res = await ApiService.get(ApiEndpoints.studentTracerMe(user.id));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _isGraduated = _isOfficiallyGraduated(decoded);
            _hasGraduationDecision = _hasOfficialGraduationDecision(decoded);
          });
          return;
        }
      }
      if (mounted) {
        setState(() {
          _isGraduated = false;
          _hasGraduationDecision = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isGraduated = false;
          _hasGraduationDecision = false;
        });
      }
    }
  }

  Future<void> _fetchFinanceSummary(UserModel user) async {
    if (mounted) setState(() => _isLoadingFinance = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentFinanceTagihan(user.id, academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true && decoded['data'] is Map<String, dynamic>) {
          if (mounted) setState(() => _financeData = decoded['data'] as Map<String, dynamic>);
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingFinance = false);
    }
  }

  Future<void> _fetchLibrarySummary(UserModel user) async {
    if (mounted) setState(() => _isLoadingLibrary = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.libraryStudentDashboard(
          studentId: user.id,
          identifier: user.nisn ?? user.nis ?? user.identifier,
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          if (mounted) setState(() => _libraryData = decoded);
          final loans = (decoded['active_loans'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          LibraryLoanNotificationService.syncWithLoans(loans);
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingLibrary = false);
    }
  }

  void _cacheBase64Logo(String key, String dataUri) {
    try {
      final commaIdx = dataUri.indexOf(',');
      if (commaIdx == -1) return;
      final b64 = dataUri.substring(commaIdx + 1).replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(b64);
      if (bytes.isNotEmpty) _decodedLogos[key] = bytes;
    } catch (_) {
      _decodedLogos.remove(key);
    }
  }

  _StudentAppMeta _appMeta(String id) {
    final eco = _ecosystemApps[id];
    if (id == 'siak') {
      final sys = SystemSettingsService.current;
      return _StudentAppMeta(
        id: 'siak',
        name: sys.systemName.isNotEmpty ? sys.systemName : (eco?.name ?? 'Cendekia'),
        tagline: 'Portal Siswa',
        logo: sys.systemLogo.isNotEmpty ? sys.systemLogo : (eco?.logo ?? ''),
      );
    }
    return eco ?? _defaultApps[id] ?? _StudentAppMeta(id: id, name: id.toUpperCase(), tagline: '');
  }

  bool _isValidRemoteLogo(String logo) {
    if (logo.isEmpty || logo == '/logo.png' || logo == '/favicon.ico') return false;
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
    final pad = size <= 40 ? 4.0 : 6.0;

    if (rawLogo.startsWith('data:image')) {
      if (!_decodedLogos.containsKey(appId)) _cacheBase64Logo(appId, rawLogo);
      final bytes = _decodedLogos[appId];
      if (bytes != null) {
        return Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: AppColors.border),
          ),
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(fallbackIcon, color: accentColor, size: iconSize),
          ),
        );
      }
    }

    if (_isValidRemoteLogo(rawLogo)) {
      final resolved = ApiEndpoints.resolveMediaUrl(rawLogo);
      if (resolved.isNotEmpty) {
        return Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: AppColors.border),
          ),
          child: Image.network(
            resolved,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(fallbackIcon, color: accentColor, size: iconSize),
          ),
        );
      }
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: fallbackBg, borderRadius: BorderRadius.circular(radius)),
      child: Icon(fallbackIcon, color: accentColor, size: iconSize),
    );
  }

  void _showAppSwitcherDialog() {
    // Ekosistem Siswa: SIAK, CBT Mandiri (Port 5005 Terisolasi), Keuangan, Perpustakaan (+ PKL khusus SMK siswa PKL)
    final visibleModules = <String>['siak', 'keuangan', 'perpustakaan', 'cbt'];
    if (_schoolType == 'SMK' && _isPklStudent) {
      visibleModules.add('pkl');
    }

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 440, maxHeight: MediaQuery.of(ctx).size.height * 0.82),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'EKOSISTEM APLIKASI SEKOLAH',
                            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.4),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pilih modul sistem untuk berpindah',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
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
                        style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: const Color(0xFF047857)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => Navigator.pop(ctx),
                      borderRadius: BorderRadius.circular(20),
                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 20, color: AppColors.textSecondary)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.92,
                  children: visibleModules.map((id) {
                    final app = _appMeta(id);
                    if (id == 'cbt') {
                      return _buildSwitcherCard(
                        id: 'cbt',
                        name: app.name,
                        tagline: app.tagline.isNotEmpty ? app.tagline : 'Ujian Mandiri',
                        icon: Icons.quiz_rounded,
                        accent: const Color(0xFF1B3B6F),
                        softBg: const Color(0xFFEEF2F8),
                        borderColor: const Color(0xFFD3DCEB),
                        ctx: ctx,
                      );
                    }
                    if (id == 'keuangan') {
                      return _buildSwitcherCard(
                        id: 'keuangan',
                        name: app.name,
                        tagline: app.tagline.isNotEmpty ? app.tagline : 'SPP & Keuangan',
                        icon: Icons.account_balance_wallet_rounded,
                        accent: const Color(0xFF059669),
                        softBg: const Color(0xFFECFDF5),
                        borderColor: const Color(0xFFA7F3D0),
                        ctx: ctx,
                      );
                    }
                    if (id == 'perpustakaan') {
                      return _buildSwitcherCard(
                        id: 'perpustakaan',
                        name: app.name,
                        tagline: app.tagline.isNotEmpty ? app.tagline : 'E-Library',
                        icon: Icons.local_library_rounded,
                        accent: const Color(0xFFB45309),
                        softBg: const Color(0xFFFFFBEB),
                        borderColor: const Color(0xFFFDE68A),
                        ctx: ctx,
                      );
                    }
                    if (id == 'pkl') {
                      return _buildSwitcherCard(
                        id: 'pkl',
                        name: app.name,
                        tagline: app.tagline.isNotEmpty ? app.tagline : 'Vokasi & DUDI',
                        icon: Icons.business_center_rounded,
                        accent: const Color(0xFF1B3B6F),
                        softBg: const Color(0xFFEEF2F8),
                        borderColor: const Color(0xFFD3DCEB),
                        ctx: ctx,
                      );
                    }
                    return _buildSwitcherCard(
                      id: 'siak',
                      name: app.name,
                      tagline: 'Portal Siswa',
                      icon: Icons.school_rounded,
                      accent: const Color(0xFF1B3B6F),
                      softBg: const Color(0xFFEFF6FF),
                      borderColor: const Color(0xFFBFDBFE),
                      ctx: ctx,
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F5F9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_rounded, size: 16, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Akses Siswa terhubung otomatis ke ${_appMeta('siak').name}, ${_appMeta('cbt').name}, ${_appMeta('keuangan').name}, & ${_appMeta('perpustakaan').name}.',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary, height: 1.35),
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

  void _switchToModule(String id) {
    if (_activeModule == id) return;
    setState(() => _activeModule = id);
    if (_user == null) return;
    if (id == 'siak' && _dashboardData == null) {
      _fetchDashboardStats(_user!);
      _fetchGraduationStatus(_user!);
    } else if (id == 'keuangan' && _financeData == null) {
      _fetchFinanceSummary(_user!);
    } else if (id == 'perpustakaan' && _libraryData == null) {
      _fetchLibrarySummary(_user!);
    }
  }

  Widget _buildSwitcherCard({
    required String id,
    required String name,
    required String tagline,
    required IconData icon,
    required Color accent,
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
          if (id == 'cbt') {
            _openCbtFromSso();
            return;
          }
          _switchToModule(id);
        },
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: isCurrent ? borderColor : AppColors.border, width: isCurrent ? 1.8 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildAppLogoBox(appId: id, fallbackIcon: icon, accentColor: accent, fallbackBg: softBg, size: 52, iconSize: 25, radius: 14),
              const SizedBox(height: 10),
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.plusJakartaSans(fontSize: 13.5, fontWeight: FontWeight.w800, color: isCurrent ? accent : AppColors.textPrimary)),
              const SizedBox(height: 2),
              Text(tagline, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: isCurrent ? accent.withValues(alpha: 0.14) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isCurrent) ...[
                      Icon(Icons.check_rounded, size: 12, color: accent),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      isCurrent ? 'Aktif' : 'Buka',
                      style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: isCurrent ? accent : AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Membuka Portal Ujian CBT Mandiri via SSO Lokal ke apiCbt (Port 5005) tanpa membebani Server SIAK
  Future<void> _openCbtFromSso() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 22),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFF1B3B6F)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Menghubungkan ke Server CBT...',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'SSO Lokal terisolasi (0% beban SIAK)',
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
                : 'Gagal terhubung ke Server CBT (${ApiEndpoints.cbtBaseUrl}). Pastikan port 5005 aktif.',
          ),
        ),
      );
    }
  }

  Future<void> _handleUnauthorizedSession() async {
    if (_redirectingUnauthorized) return;
    _redirectingUnauthorized = true;
    await StorageService.clearAuth();
    if (!mounted) return;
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

  Future<void> _handleLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Konfirmasi Keluar'),
        content: const Text('Apakah Anda yakin ingin keluar dari akun Siswa ini?'),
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

  String _formatRp(dynamic val) {
    final n = double.tryParse('${val ?? 0}')?.round() ?? 0;
    final str = n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return 'Rp $str';
  }

  Widget _buildMenuCard(String title, String desc, IconData icon, Color color, VoidCallback onTap, {String? tag}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 8, offset: const Offset(0, 2)),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(13)),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.8, color: AppColors.textPrimary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (tag != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                          child: Text(tag, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(desc, style: GoogleFonts.plusJakartaSans(fontSize: 11.8, color: AppColors.textSecondary)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }

  Widget _buildKeuanganBody() {
    final keuApp = _appMeta('keuangan');
    final siakApp = _appMeta('siak');
    final bank = _financeData?['bank_sekolah'] as Map<String, dynamic>?;
    final spp = (_financeData?['spp'] is List) ? (_financeData!['spp'] as List).whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];
    final nonSpp = (_financeData?['non_spp'] is List) ? (_financeData!['non_spp'] as List).whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];

    double tunggakan = 0;
    double menunggu = 0;
    int lunas = 0;
    for (final b in spp) {
      final st = (b['status']?.toString() ?? '').toLowerCase();
      final lbl = (b['status_label']?.toString() ?? '').toLowerCase();
      final nom = double.tryParse('${b['nominal_akhir'] ?? 0}') ?? 0;
      if (lbl == 'menunggu_verifikasi') {
        menunggu += nom;
      } else if (st == 'belum_bayar') {
        tunggakan += nom;
      } else if (st == 'lunas' || st == 'bebas') {
        lunas++;
      }
    }
    for (final nb in nonSpp) {
      tunggakan += double.tryParse('${nb['sisa_tagihan'] ?? 0}') ?? 0;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF065F46), Color(0xFF059669)]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
                    child: Text('PORTAL KEUANGAN SISWA', style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                  ),
                  Text(keuApp.name, style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 12),
              Text('Total Tunggakan Aktif', style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.85), fontSize: 11.5)),
              const SizedBox(height: 2),
              Text(_formatRp(tunggakan), style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_isLoadingFinance && _financeData == null)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(color: Color(0xFF059669))))
        else
          Row(
            children: [
              Expanded(
                child: SiakKpiMetricCard(
                  label: 'Progres SPP',
                  value: '$lunas/${spp.length}',
                  subLabel: 'Bulan Lunas / Bebas',
                  cornerIcon: Icons.check_circle_outline_rounded,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentFinanceScreen(initialTab: 0))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SiakKpiMetricCard(
                  label: 'Menunggu Verifikasi',
                  value: menunggu > 0 ? _formatRp(menunggu) : 'Rp 0',
                  subLabel: 'Transfer diproses',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentFinanceScreen(initialTab: 2))),
                ),
              ),
            ],
          ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Layanan ${keuApp.name}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 16.5, color: AppColors.textPrimary)),
            TextButton.icon(
              onPressed: () => _switchToModule('siak'),
              icon: const Icon(Icons.arrow_back_rounded, size: 14),
              label: Text('Ke ${siakApp.name}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 560 ? 3 : 3;
            return GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 114,
              ),
              children: [
                SiakTwoToneMenuTile(
                  label: 'Tagihan SPP\n& Non-SPP',
                  icon: Icons.receipt_long_rounded,
                  badgeIcon: Icons.payments_rounded,
                  primaryColor: const Color(0xFF065F46),
                  badgeColor: const Color(0xFF10B981),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentFinanceScreen(initialTab: 0))),
                ),
                SiakTwoToneMenuTile(
                  label: 'Bayar / Upload\nBukti',
                  icon: Icons.upload_file_rounded,
                  badgeText: 'Transfer',
                  primaryColor: const Color(0xFF065F46),
                  badgeColor: const Color(0xFF059669),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentFinanceScreen(initialTab: 1))),
                ),
                SiakTwoToneMenuTile(
                  label: 'Riwayat\nPembayaran',
                  icon: Icons.history_rounded,
                  badgeIcon: Icons.verified_rounded,
                  primaryColor: const Color(0xFF065F46),
                  badgeColor: const Color(0xFF10B981),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentFinanceScreen(initialTab: 2))),
                ),
              ],
            );
          },
        ),
        if (bank != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: const Color(0xFF0F172A).withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 3)),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.account_balance_rounded, color: Color(0xFF059669), size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${bank['bank_name'] ?? 'Rekening Sekolah'} • ${bank['bank_account_number'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 12.8, color: AppColors.textPrimary)),
                      Text('a.n. ${bank['bank_account_holder'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                if ((bank['bank_account_number']?.toString() ?? '').isNotEmpty && bank['bank_account_number'].toString() != '-')
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 18, color: Color(0xFF059669)),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: bank['bank_account_number'].toString()));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Color(0xFF059669), content: Text('Nomor rekening disalin!')));
                    },
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPerpustakaanBody() {
    final libApp = _appMeta('perpustakaan');
    final siakApp = _appMeta('siak');
    final stats = _libraryData?['stats'] as Map<String, dynamic>?;
    final activeLoans = (_libraryData?['active_loans'] is List) ? (_libraryData!['active_loans'] as List).whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];
    final activeCount = stats?['active_loans_count'] ?? activeLoans.length;
    final remQuota = stats?['remaining_quota'] ?? 2;
    final isClear = stats?['is_clear'] == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isLoadingLibrary && _libraryData == null)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(color: Color(0xFFB45309))))
        else
          Row(
            children: [
              Expanded(
                child: SiakKpiMetricCard(
                  label: 'Buku Dipinjam',
                  value: '$activeCount',
                  subLabel: 'Sisa kuota: $remQuota buku',
                  cornerIcon: Icons.menu_book_rounded,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentLibraryScreen(initialTab: 1))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SiakKpiMetricCard(
                  label: 'Bebas Pustaka',
                  value: isClear ? 'Bebas' : 'Aktif',
                  subLabel: isClear ? 'Memenuhi syarat SKBP' : 'Ada pinjaman aktif',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentLibraryScreen(initialTab: 3))),
                ),
              ),
            ],
          ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Layanan ${libApp.name}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 16.5, color: AppColors.textPrimary)),
            TextButton.icon(
              onPressed: () => _switchToModule('siak'),
              icon: const Icon(Icons.arrow_back_rounded, size: 14),
              label: Text('Ke ${siakApp.name}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 560 ? 4 : 2;
            return GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 114,
              ),
              children: [
                SiakTwoToneMenuTile(
                  label: 'Cari Buku\n(OPAC)',
                  icon: Icons.search_rounded,
                  badgeText: 'OPAC',
                  primaryColor: const Color(0xFF92400E),
                  badgeColor: const Color(0xFFD97706),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentLibraryScreen(initialTab: 0))),
                ),
                SiakTwoToneMenuTile(
                  label: 'Buku\nDipinjam',
                  icon: Icons.menu_book_rounded,
                  badgeText: '$activeCount Aktif',
                  primaryColor: const Color(0xFF92400E),
                  badgeColor: const Color(0xFFD97706),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentLibraryScreen(initialTab: 1))),
                ),
                SiakTwoToneMenuTile(
                  label: 'Riwayat\nPinjaman',
                  icon: Icons.history_rounded,
                  badgeIcon: Icons.schedule_rounded,
                  primaryColor: const Color(0xFF92400E),
                  badgeColor: const Color(0xFFD97706),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentLibraryScreen(initialTab: 2))),
                ),
                SiakTwoToneMenuTile(
                  label: 'Bebas Pustaka\n(SKBP)',
                  icon: Icons.verified_user_rounded,
                  badgeIcon: Icons.check_rounded,
                  primaryColor: const Color(0xFF92400E),
                  badgeColor: const Color(0xFF059669),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentLibraryScreen(initialTab: 3))),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  void _openStudentCardDialog() {
    final student = _dashboardData?['student'] as Map<String, dynamic>?;
    final cls = _dashboardData?['class'] as Map<String, dynamic>?;
    final studentMap = student != null
        ? Map<String, dynamic>.from(student)
        : <String, dynamic>{
            'id': _user?.id ?? '',
            'name': _user?.name ?? 'Siswa',
            'nis': _user?.nis ?? '-',
            'nisn': _user?.nisn ?? '-',
            'photo': _user?.photo ?? '',
          };
    final classMap = cls != null
        ? Map<String, dynamic>.from(cls)
        : <String, dynamic>{
            'name': _user?.className ?? '-',
          };
    showDialog(
      context: context,
      builder: (_) => StudentCardDialog(
        student: studentMap,
        classInfo: classMap,
      ),
    );
  }

  String _announcementKey(Map<String, dynamic> ann) {
    final id = ann['id']?.toString().trim() ?? '';
    if (id.isNotEmpty) return 'id:$id';
    final title = ann['title']?.toString().trim() ?? '';
    final date = ann['created_at']?.toString().trim() ?? ann['date']?.toString().trim() ?? '';
    final desc = ann['description']?.toString().trim() ?? '';
    return '$title|$date|${desc.length}';
  }

  void _showAnnouncementsPopover(List<Map<String, dynamic>> announcements) {
    // Tandai seluruh pengumuman yang dibuka sebagai sudah dibaca agar titik merah hilang permanen
    if (announcements.isNotEmpty) {
      final updated = Set<String>.from(_readAnnouncementKeys)
        ..addAll(announcements.map(_announcementKey));
      if (updated.length != _readAnnouncementKeys.length) {
        setState(() => _readAnnouncementKeys = updated);
        final uid = _user?.id;
        if (uid != null && uid.isNotEmpty) {
          StorageService.saveReadAnnouncementKeys(uid, updated);
        }
      }
    }

    final screen = MediaQuery.sizeOf(context);
    double topOffset = MediaQuery.paddingOf(context).top + 56;
    double rightOffset = 14;

    final box = _notifBtnKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      final pos = box.localToGlobal(Offset.zero);
      topOffset = pos.dy + box.size.height + 4;
      rightOffset = (screen.width - (pos.dx + box.size.width)).clamp(10.0, screen.width - 260.0);
    }

    final panelWidth = (screen.width - 28).clamp(260.0, 350.0);
    final maxPanelHeight = (screen.height - topOffset - 24).clamp(180.0, 420.0);

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Tutup Notifikasi',
      barrierColor: Colors.black.withValues(alpha: 0.16),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (ctx, _, __) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final currentItems = announcements
              .where((a) => !_dismissedAnnouncementKeys.contains(_announcementKey(a)))
              .toList();

          void dismissOne(Map<String, dynamic> ann) {
            final key = _announcementKey(ann);
            final updatedDismissed = Set<String>.from(_dismissedAnnouncementKeys)..add(key);
            final updatedRead = Set<String>.from(_readAnnouncementKeys)..add(key);
            setState(() {
              _dismissedAnnouncementKeys = updatedDismissed;
              _readAnnouncementKeys = updatedRead;
            });
            setModalState(() {});
            final uid = _user?.id;
            if (uid != null && uid.isNotEmpty) {
              StorageService.saveDismissedAnnouncementKeys(uid, updatedDismissed);
              StorageService.saveReadAnnouncementKeys(uid, updatedRead);
            }
          }

          void dismissAll() {
            final keys = currentItems.map(_announcementKey);
            final updatedDismissed = Set<String>.from(_dismissedAnnouncementKeys)..addAll(keys);
            final updatedRead = Set<String>.from(_readAnnouncementKeys)..addAll(keys);
            setState(() {
              _dismissedAnnouncementKeys = updatedDismissed;
              _readAnnouncementKeys = updatedRead;
            });
            setModalState(() {});
            final uid = _user?.id;
            if (uid != null && uid.isNotEmpty) {
              StorageService.saveDismissedAnnouncementKeys(uid, updatedDismissed);
              StorageService.saveReadAnnouncementKeys(uid, updatedRead);
            }
          }

          return Stack(
            children: [
              Positioned(
                top: topOffset,
                right: rightOffset,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    width: panelWidth,
                    constraints: BoxConstraints(maxHeight: maxPanelHeight),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.16),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header Popover
                        Container(
                          padding: const EdgeInsets.fromLTRB(14, 11, 10, 10),
                          decoration: const BoxDecoration(
                            color: AppColors.background,
                            border: Border(bottom: BorderSide(color: AppColors.border)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.notifications_active_rounded, color: AppColors.navyIcon, size: 19),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Notifikasi (${currentItems.length})',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13.2,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              if (currentItems.isNotEmpty) ...[
                                InkWell(
                                  onTap: dismissAll,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                                    child: Text(
                                      'Hapus Semua',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.danger,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                              ],
                              InkWell(
                                onTap: () => Navigator.pop(ctx),
                                borderRadius: BorderRadius.circular(20),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(Icons.close_rounded, size: 18, color: AppColors.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Isi Daftar Pengumuman
                        if (currentItems.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.notifications_off_outlined, size: 28, color: AppColors.textMuted.withValues(alpha: 0.7)),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Tidak ada notifikasi.',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12.2, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          Flexible(
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(12),
                              itemCount: currentItems.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final ann = currentItems[idx];
                                return Container(
                                  padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
                                  decoration: BoxDecoration(
                                    color: AppColors.background,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ann['title']?.toString() ?? '-',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12.8,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            if ((ann['description']?.toString() ?? '').isNotEmpty) ...[
                                              const SizedBox(height: 3),
                                              Text(
                                                ann['description']?.toString() ?? '',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 11.5,
                                                  color: AppColors.textSecondary,
                                                  height: 1.38,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      InkWell(
                                        onTap: () => dismissOne(ann),
                                        borderRadius: BorderRadius.circular(8),
                                        child: const Padding(
                                          padding: EdgeInsets.all(5),
                                          child: Icon(Icons.delete_outline_rounded, size: 17, color: AppColors.textMuted),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );
  }

  void _showAttendanceSummarySheet(Map<String, dynamic>? att) {
    final pct = att?['percentage'] ?? 100;
    final present = att?['present'] ?? 0;
    final total = att?['total_meetings'] ?? 0;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Ringkasan Presensi Kelas',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.activeGreen.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '$pct% Hadir',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.activeGreen,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '$present dari $total pertemuan tercatat semester ini.',
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _attChip('Hadir', '${att?['present'] ?? 0}', AppColors.success),
                  const SizedBox(width: 6),
                  _attChip('Sakit', '${att?['sick'] ?? 0}', AppColors.warning),
                  const SizedBox(width: 6),
                  _attChip('Izin', '${att?['permit'] ?? 0}', AppColors.info),
                  const SizedBox(width: 6),
                  _attChip('Dispen', '${att?['dispensation'] ?? 0}', const Color(0xFF1B3B6F)),
                  const SizedBox(width: 6),
                  _attChip('Alpa', '${att?['absent'] ?? 0}', AppColors.danger),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final student = _dashboardData?['student'] as Map<String, dynamic>?;
    final cls = _dashboardData?['class'] as Map<String, dynamic>?;
    final stats = _dashboardData?['stats'] as Map<String, dynamic>?;
    final att = stats?['attendance'] as Map<String, dynamic>?;
    final today = _dashboardData?['today'] as Map<String, dynamic>?;
    final todayLessons = (today?['lessons'] is List) ? (today!['lessons'] as List).whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];
    final rawAnnouncements = (_dashboardData?['announcements'] is List) ? (_dashboardData!['announcements'] as List).whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];
    final announcements = rawAnnouncements.where((a) => !_dismissedAnnouncementKeys.contains(_announcementKey(a))).toList();

    final name = student?['name']?.toString() ?? _user?.name ?? 'Siswa';
    final nisn = student?['nisn']?.toString() ?? _user?.nisn ?? '-';
    final nis = student?['nis']?.toString() ?? _user?.nis ?? '-';
    final className = cls?['name']?.toString() ?? _user?.className ?? '-';
    final classRoom = cls?['room']?.toString() ?? '-';
    final photoUrl = ApiEndpoints.resolveMediaUrl(student?['photo']?.toString() ?? _user?.photo);
    final hasRemotePhoto = photoUrl.isNotEmpty && !photoUrl.startsWith('data:image');
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'S';

    final isKeu = _activeModule == 'keuangan';
    final isPerpus = _activeModule == 'perpustakaan';
    final isPkl = _activeModule == 'pkl';

    // SIAK memakai Deep Navy, modul lain memakai palet khas masing-masing
    final headerColor = isKeu
        ? const Color(0xFF065F46)
        : isPerpus
            ? const Color(0xFF92400E)
            : isPkl
                ? const Color(0xFF3730A3)
                : AppColors.primary;

    final nisNisnLabel = (nis != '-' && nis.isNotEmpty && nisn != '-' && nisn.isNotEmpty)
        ? '$nis / $nisn'
        : (nisn != '-' && nisn.isNotEmpty ? nisn : nis);

    return ValueListenableBuilder<SystemBranding>(
      valueListenable: SystemSettingsService.brandingNotifier,
      builder: (context, branding, _) {
        final currentApp = _appMeta(_activeModule);
        final brandWordmark = currentApp.name.isNotEmpty ? currentApp.name.toUpperCase() : 'SIAK';
        final attPct = att?['percentage'] ?? 100;
        final totalSubjects = stats?['total_subjects'] ?? 0;
        final totalJp = stats?['total_jp'] ?? 0;

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
          child: Scaffold(
            backgroundColor: headerColor,
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // ==================== HEADER NAVY ATAS (GAYA MOCKUP SIAK) ====================
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 14, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Baris Brand Wordmark + Ikon Aksi
                        Row(
                          children: [
                            if (Navigator.canPop(context)) ...[
                              InkWell(
                                onTap: () => Navigator.maybePop(context),
                                borderRadius: BorderRadius.circular(10),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 19),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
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
                            ),
                            IconButton(
                              tooltip: 'Pindah Aplikasi / Ekosistem',
                              onPressed: _showAppSwitcherDialog,
                              icon: const Icon(Icons.grid_view_rounded, color: Colors.white, size: 22),
                            ),
                            IconButton(
                              key: _notifBtnKey,
                              tooltip: 'Pengumuman Sekolah',
                              onPressed: () => _showAnnouncementsPopover(announcements),
                              icon: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  const Icon(Icons.notifications_none_rounded, color: Colors.white, size: 24),
                                  if (announcements.any((a) => !_readAnnouncementKeys.contains(_announcementKey(a))))
                                    Positioned(
                                      right: 1,
                                      top: 1,
                                      child: Container(
                                        width: 8.5,
                                        height: 8.5,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEF4444),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: headerColor, width: 1.4),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Baris Profil Siswa di Header (ketuk untuk melihat E-Kartu Pelajar)
                        InkWell(
                          onTap: _openStudentCardDialog,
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
                                radius: 31,
                                backgroundColor: Colors.white.withValues(alpha: 0.18),
                                backgroundImage: hasRemotePhoto ? NetworkImage(photoUrl) : null,
                                onBackgroundImageError: hasRemotePhoto ? (_, __) {} : null,
                                child: !hasRemotePhoto
                                    ? Text(
                                        initial,
                                        style: GoogleFonts.plusJakartaSans(
                                          color: Colors.white,
                                          fontSize: 22,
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
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white,
                                      fontSize: 18.5,
                                      fontWeight: FontWeight.w800,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Siswa - $className${_schoolType.isNotEmpty ? ' • $_schoolType' : ''}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'NIS/NISN : $nisNisnLabel',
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
                        onRefresh: _loadInitialData,
                        color: AppColors.primary,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isKeu)
                                _buildKeuanganBody()
                              else if (isPerpus)
                                _buildPerpustakaanBody()
                              else if (isPkl) ...[
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('Layanan PKL Siswa', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
                                    TextButton.icon(
                                      onPressed: () => _switchToModule('siak'),
                                      icon: const Icon(Icons.arrow_back_rounded, size: 14),
                                      label: Text('Ke ${_appMeta('siak').name}', style: const TextStyle(fontSize: 12)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _buildMenuCard('Jurnal & Status PKL', 'Catat kegiatan harian & pantau pembimbing DUDI', Icons.business_center_rounded, const Color(0xFF1B3B6F), () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StudentPklScreen()))),
                              ] else ...[
                                if (_errorMessage != null) ...[
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppColors.danger.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                                    ),
                                    child: Text(_errorMessage!, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.danger)),
                                  ),
                                  const SizedBox(height: 14),
                                ],

                                if (_user?.mustChangePassword == true) ...[
                                  InkWell(
                                    onTap: () async {
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute(builder: (_) => const StudentAccountScreen()),
                                      );
                                      final freshUser = await StorageService.getUser();
                                      if (freshUser != null && mounted) {
                                        setState(() => _user = UserModel.fromJson(freshUser));
                                      }
                                    },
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
                                            child: const Icon(Icons.vpn_key_outlined, color: Color(0xFFB45309), size: 18),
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
                                                  'Akun masih memakai sandi bawaan Tanggal Lahir.',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 10.8,
                                                    color: const Color(0xFFB45309),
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
                                              'Ganti',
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

                                // 1. DUA KARTU KPI BESAR (Berdampingan)
                                if (_isLoading && _dashboardData == null)
                                  const Center(
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(vertical: 20),
                                      child: CircularProgressIndicator(color: AppColors.primary),
                                    ),
                                  )
                                else ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: SiakKpiMetricCard(
                                          label: 'Mata Pelajaran',
                                          value: '$totalSubjects',
                                          subLabel: '$totalJp JP / minggu',
                                          cornerIcon: Icons.bar_chart_rounded,
                                          onTap: () => Navigator.push(
                                            context,
                                            MaterialPageRoute(builder: (_) => const StudentScheduleScreen()),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: SiakKpiMetricCard(
                                          label: 'Kehadiran',
                                          value: '$attPct%',
                                          subLabel: '${att?['present'] ?? 0}/${att?['total_meetings'] ?? 0} pertemuan',
                                          onTap: () => _showAttendanceSummarySheet(att),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),

                                  // 3. GRID MENU LAYANAN SIAK SISWA (Responsif HP & Tablet, tinggi kartu tetap rapi)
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
                                          MaterialPageRoute(builder: (_) => const StudentProfileScreen()),
                                        ),
                                      ),
                                      SiakTwoToneMenuTile(
                                        label: 'Data\nKeluarga',
                                        icon: Icons.family_restroom_rounded,
                                        badgeIcon: Icons.groups_rounded,
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentFamilyScreen()),
                                        ),
                                      ),
                                      if (_hasGraduationDecision)
                                        SiakTwoToneMenuTile(
                                          label: 'SKL Online',
                                          icon: Icons.workspace_premium_rounded,
                                          badgeText: 'Lulus',
                                          onTap: () => Navigator.push(
                                            context,
                                            MaterialPageRoute(builder: (_) => const StudentSklScreen()),
                                          ),
                                        ),
                                      if (_isGraduated)
                                        SiakTwoToneMenuTile(
                                          label: 'Tracer Study\nAlumni',
                                          icon: Icons.school_rounded,
                                          badgeText: 'Alumni',
                                          onTap: () => Navigator.push(
                                            context,
                                            MaterialPageRoute(builder: (_) => const StudentTracerStudyScreen()),
                                          ),
                                        ),
                                      SiakTwoToneMenuTile(
                                        label: 'Jadwal\nPelajaran',
                                        icon: Icons.calendar_month_rounded,
                                        badgeIcon: Icons.schedule_rounded,
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentScheduleScreen()),
                                        ),
                                      ),
                                      SiakTwoToneMenuTile(
                                        label: 'Catatan\nPerilaku',
                                        icon: Icons.shield_outlined,
                                        badgeIcon: Icons.verified_rounded,
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentBehaviorScreen()),
                                        ),
                                      ),
                                      SiakTwoToneMenuTile(
                                        label: 'Minat Bakat\n& Karir',
                                        icon: Icons.explore_rounded,
                                        badgeText: 'BK',
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentCareerScreen()),
                                        ),
                                      ),
                                      SiakTwoToneMenuTile(
                                        label: 'Ekstra-\nkurikuler',
                                        icon: Icons.military_tech_rounded,
                                        badgeIcon: Icons.star_rounded,
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentExtracurricularScreen()),
                                        ),
                                      ),
                                      SiakTwoToneMenuTile(
                                        label: 'Pengaturan\nAkun',
                                        icon: Icons.manage_accounts_outlined,
                                        badgeIcon: Icons.lock_rounded,
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentAccountScreen()),
                                        ),
                                      ),
                                    ],
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 22),

                                  // 4. JADWAL HARI INI (Dengan Bilah Kiri Navy & Oranye)
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Jadwal Hari Ini',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentScheduleScreen()),
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: AppColors.navyIcon,
                                          padding: const EdgeInsets.symmetric(horizontal: 6),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        child: Text(
                                          'Semua',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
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
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFF0F172A).withValues(alpha: 0.045),
                                            blurRadius: 12,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(Icons.event_available_rounded, color: AppColors.navyIcon.withValues(alpha: 0.6), size: 22),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              'Tidak ada jadwal pelajaran tatap muka hari ini (${today?['day_name'] ?? 'Hari Ini'}).',
                                              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    ...todayLessons.asMap().entries.map((entry) {
                                      final idx = entry.key;
                                      final l = entry.value;
                                      final roomOrTeacher = (l['room_name']?.toString().trim().isNotEmpty == true)
                                          ? l['room_name'].toString()
                                          : (l['teacher_name']?.toString().trim().isNotEmpty == true
                                              ? l['teacher_name'].toString()
                                              : (classRoom != '-' ? 'Ruang $classRoom' : 'Ruang $className'));
                                      return SiakScheduleAccentCard(
                                        title: l['subject_name']?.toString() ?? '-',
                                        subtitle: roomOrTeacher,
                                        timeRange: '${l['start_time'] ?? '--:--'} - ${l['end_time'] ?? '--:--'}',
                                        accentColor: idx.isEven ? AppColors.navyIcon : AppColors.accent,
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const StudentScheduleScreen()),
                                        ),
                                      );
                                    }),
                                ],
                              ],

                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: OutlinedButton.icon(
                                  onPressed: _handleLogout,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.danger,
                                    side: BorderSide(color: AppColors.danger.withValues(alpha: 0.45)),
                                    backgroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  ),
                                  icon: const Icon(Icons.logout_rounded, size: 19),
                                  label: Text('Keluar dari Akun', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
                                ),
                              ),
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

  Widget _attChip(String label, String count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Text(count, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 14, color: color)),
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.w600, color: color)),
          ],
        ),
      ),
    );
  }
}
