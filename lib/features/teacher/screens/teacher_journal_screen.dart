import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/teacher_schedule_notification_service.dart';
import '../services/journal_photo_watermark_service.dart';

const List<String> _monthNamesIndo = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

const List<String> _shortDaysIndo = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
const List<String> _shortMonthsIndo = [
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

String _formatShortDateIndo(String? dateStr) {
  if (dateStr == null || dateStr.trim().isEmpty) return '-';
  final clean = dateStr.trim().length >= 10 ? dateStr.trim().substring(0, 10) : dateStr.trim();
  final dt = DateTime.tryParse(clean);
  if (dt == null) return dateStr;
  final dayStr = _shortDaysIndo[dt.weekday % 7];
  final monthStr = (dt.month >= 1 && dt.month <= 12) ? _shortMonthsIndo[dt.month] : '${dt.month}';
  return '$dayStr, ${dt.day} $monthStr ${dt.year}';
}

String _formatLongDateIndo(String? dateStr) {
  if (dateStr == null || dateStr.trim().isEmpty) return '-';
  final clean = dateStr.trim().length >= 10 ? dateStr.trim().substring(0, 10) : dateStr.trim();
  final dt = DateTime.tryParse(clean);
  if (dt == null) return dateStr;
  final monthStr = (dt.month >= 1 && dt.month <= 12) ? _monthNamesIndo[dt.month - 1] : '${dt.month}';
  return '${dt.day} $monthStr ${dt.year}';
}

/// Model sementara untuk pratinjau foto (Modal 1) persis seperti activePhotoData di Web
class _ActivePhotoPayload {
  final Uint8List? imageBytes;
  final String? imageUrl;
  final bool isBase64;
  final String? base64DataUri;
  final JournalLocationData? coords;
  final String? displayTimestamp;
  final String? sqlTimestamp;
  final String? gpsWarning;
  final String mode;

  const _ActivePhotoPayload({
    this.imageBytes,
    this.imageUrl,
    required this.isBase64,
    this.base64DataUri,
    this.coords,
    this.displayTimestamp,
    this.sqlTimestamp,
    this.gpsWarning,
    required this.mode,
  });
}

class TeacherJournalScreen extends StatefulWidget {
  const TeacherJournalScreen({super.key});

  @override
  State<TeacherJournalScreen> createState() => _TeacherJournalScreenState();
}

class _TeacherJournalScreenState extends State<TeacherJournalScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();

  bool _isInitialLoading = true;
  bool _isTableLoading = true;
  bool _isProcessingPhoto = false;
  String _processingMessage = '';
  String? _errorMessage;

  String _teacherId = '';
  String _teacherFormattedName = 'Guru Pengajar';
  String _teacherNip = '';
  SchoolWatermarkInfo _schoolInfo = const SchoolWatermarkInfo(locationName: 'Area Sekolah');

  // Tahun Ajaran Aktif
  Map<String, dynamic>? _activeAcademicYear;
  int? get _selectedYearId => _activeAcademicYear?['id'] != null
      ? int.tryParse(_activeAcademicYear!['id'].toString())
      : null;

  // Filter Bulan, Tahun, Kelas, Status, Pencarian (Persis Web)
  int _selectedMonth = DateTime.now().month;
  int _selectedYearNum = DateTime.now().year;
  String _classFilter = 'all';
  String _statusFilter = 'all'; // 'all', 'unfilled', 'completed'
  String _searchQuery = '';

  // Data dari Backend (Sama Persis Endpoint Web NextSiak)
  Map<String, dynamic>? _todayStatus;
  Map<String, dynamic>? _monthlyTableData;
  Map<String, dynamic>? _monthlyStats;
  Map<String, dynamic>? _performance;

  // Mode per sesi ("${lesson_id}_${date}" -> 'tatap_muka' | 'penugasan' | 'digantikan')
  final Map<String, String> _sessionModes = {};

  // Pengingat Lokal Isi Jurnal Mengajar (0% beban server)
  TeacherJournalReminderState _journalReminder = const TeacherJournalReminderState();
  bool _isSyncingJournalReminder = false;
  final List<int> _afterMinuteOptions = const [0, 5, 10, 15, 30];

  @override
  void initState() {
    super.initState();
    _loadAndSyncJournalReminder();
    _initScreen();
  }

  Future<void> _loadAndSyncJournalReminder() async {
    final st = await TeacherScheduleNotificationService.loadJournalState();
    if (mounted) setState(() => _journalReminder = st);
    final synced = await TeacherScheduleNotificationService.syncJournalFromServer(
      requestPermissionIfNeeded: false,
    );
    if (mounted) setState(() => _journalReminder = synced);
  }

  Future<void> _toggleJournalReminder(bool nextEnabled) async {
    setState(() => _isSyncingJournalReminder = true);
    try {
      if (nextEnabled) {
        final ok = await TeacherScheduleNotificationService.requestPermission();
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: AppColors.danger,
              content: Text('Izin notifikasi belum aktif di Pengaturan HP.'),
            ),
          );
          return;
        }
      }
      await TeacherScheduleNotificationService.saveJournalPreferences(enabled: nextEnabled);
      final updated = await TeacherScheduleNotificationService.syncJournalFromServer(
        requestPermissionIfNeeded: nextEnabled,
      );
      if (!mounted) return;
      setState(() => _journalReminder = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: nextEnabled ? AppColors.success : AppColors.textSecondary,
          content: Text(
            nextEnabled
                ? 'Pengingat isi jurnal aktif (${updated.scheduledCount} alarm mingguan).'
                : 'Pengingat isi jurnal dinonaktifkan.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSyncingJournalReminder = false);
    }
  }

  Future<void> _selectJournalAfterMinutes(int minutes) async {
    if (_journalReminder.afterMinutes == minutes) return;
    setState(() => _isSyncingJournalReminder = true);
    try {
      await TeacherScheduleNotificationService.saveJournalPreferences(afterMinutes: minutes);
      final updated = await TeacherScheduleNotificationService.syncJournalFromServer(
        requestPermissionIfNeeded: _journalReminder.enabled,
      );
      if (!mounted) return;
      setState(() => _journalReminder = updated);
    } finally {
      if (mounted) setState(() => _isSyncingJournalReminder = false);
    }
  }

  Future<void> _toggleJournalDailyRecap(bool nextVal) async {
    setState(() => _isSyncingJournalReminder = true);
    try {
      await TeacherScheduleNotificationService.saveJournalPreferences(dailyRecapEnabled: nextVal);
      final updated = await TeacherScheduleNotificationService.syncJournalFromServer(
        requestPermissionIfNeeded: _journalReminder.enabled,
      );
      if (mounted) setState(() => _journalReminder = updated);
    } finally {
      if (mounted) setState(() => _isSyncingJournalReminder = false);
    }
  }

  Future<void> _handleTestJournalNotif() async {
    final ok = await TeacherScheduleNotificationService.sendJournalTestNotification();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: ok ? AppColors.success : AppColors.danger,
        content: Text(
          ok
              ? 'Notifikasi uji coba isi jurnal dikirim! Cek bilah notifikasi HP Anda.'
              : 'Gagal mengirim notifikasi. Pastikan izin notifikasi aktif.',
        ),
      ),
    );
  }

  Future<void> _handleRequestJournalExactAlarm() async {
    final ok = await TeacherScheduleNotificationService.requestExactAlarmPermission();
    final updated = await TeacherScheduleNotificationService.syncJournalFromServer();
    if (!mounted) return;
    setState(() => _journalReminder = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: ok ? AppColors.success : AppColors.warning,
        content: Text(
          ok
              ? 'Alarm presisi aktif! Pengingat isi jurnal akan muncul tepat waktu.'
              : 'Izin alarm presisi dapat diatur dari Pengaturan HP → Alarm & Pengingat.',
        ),
      ),
    );
  }

  Widget _buildJournalReminderCard() {
    if (kIsWeb) return const SizedBox.shrink();
    final enabled = _journalReminder.enabled;
    final afterLabel = _journalReminder.afterMinutes == 0
        ? 'tepat saat jam selesai'
        : '${_journalReminder.afterMinutes} menit setelah mengajar';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: enabled ? const Color(0xFF0D9488).withValues(alpha: 0.35) : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: (enabled ? const Color(0xFF0D9488) : AppColors.textMuted).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  enabled ? Icons.edit_notifications_rounded : Icons.notifications_off_outlined,
                  size: 19,
                  color: enabled ? const Color(0xFF0D9488) : AppColors.textMuted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pengingat Isi Jurnal Mengajar',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      enabled
                          ? '${_journalReminder.scheduledCount} alarm aktif • $afterLabel'
                          : 'Nonaktif • Aktifkan agar jurnal KBM tidak terlewat',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (_isSyncingJournalReminder)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0D9488)))
              else
                Switch(
                  value: enabled,
                  activeThumbColor: const Color(0xFF0D9488),
                  onChanged: _toggleJournalReminder,
                ),
            ],
          ),
          if (enabled) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _afterMinuteOptions.map((m) {
                  final sel = _journalReminder.afterMinutes == m;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(m == 0 ? 'Saat Selesai' : '+$m mnt'),
                      selected: sel,
                      selectedColor: const Color(0xFF0D9488),
                      labelStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: sel ? Colors.white : AppColors.textPrimary,
                      ),
                      onSelected: (_) => _selectJournalAfterMinutes(m),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                FilterChip(
                  label: const Text('Rekap Sore 15:00'),
                  selected: _journalReminder.dailyRecapEnabled,
                  selectedColor: const Color(0xFFF0FDFA),
                  checkmarkColor: const Color(0xFF0D9488),
                  labelStyle: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _journalReminder.dailyRecapEnabled ? const Color(0xFF0F766E) : AppColors.textSecondary,
                  ),
                  side: BorderSide(
                    color: _journalReminder.dailyRecapEnabled ? const Color(0xFF0D9488) : AppColors.border,
                  ),
                  onSelected: _toggleJournalDailyRecap,
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _handleTestJournalNotif,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF0D9488),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.send_rounded, size: 13),
                  label: const Text('Tes', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
                if (defaultTargetPlatform == TargetPlatform.android && !_journalReminder.exactAlarmGranted) ...[
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: _handleRequestJournalExactAlarm,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFB45309),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Presisi', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Daftar Bulan dari Awal Semester s.d. Bulan Saat Ini (Persis logika availableMonths di Web)
  List<({int month, int year, String label})> get _availableMonths {
    final now = DateTime.now();
    final currentYear = now.year;
    final currentMonth = now.month;

    final semester = (_activeAcademicYear?['semester'] ?? '').toString().toLowerCase();
    final isGenap = semester == 'genap';
    final int startMonth = isGenap ? 1 : 7;
    final int endMonth = isGenap ? 6 : 12;

    int semYear = currentYear;
    final yearStr = (_activeAcademicYear?['year'] ?? '').toString().trim();
    if (yearStr.isNotEmpty) {
      final parts = yearStr.split('/');
      if (isGenap && parts.length > 1) {
        semYear = int.tryParse(parts[1].trim()) ?? currentYear;
      } else if (parts.isNotEmpty) {
        semYear = int.tryParse(parts[0].trim()) ?? currentYear;
      }
    } else if (_activeAcademicYear?['start_date'] != null) {
      final parsed = DateTime.tryParse(_activeAcademicYear!['start_date'].toString());
      if (parsed != null) semYear = parsed.year;
    }

    int maxMonth = endMonth;
    if (semYear == currentYear) {
      if (currentMonth >= startMonth && currentMonth <= endMonth) {
        maxMonth = currentMonth;
      } else if (currentMonth < startMonth) {
        maxMonth = startMonth;
      } else {
        maxMonth = endMonth;
      }
    } else if (semYear < currentYear) {
      maxMonth = endMonth;
    } else {
      maxMonth = startMonth;
    }

    final list = <({int month, int year, String label})>[];
    for (int m = startMonth; m <= maxMonth; m++) {
      list.add((month: m, year: semYear, label: _monthNamesIndo[m - 1]));
    }
    return list;
  }

  Future<void> _initScreen() async {
    setState(() {
      _isInitialLoading = true;
      _errorMessage = null;
    });

    try {
      final user = await StorageService.getUser();
      final tid = user?['id']?.toString() ?? '';
      if (tid.isEmpty) {
        setState(() {
          _errorMessage = 'Sesi guru tidak ditemukan. Silakan login kembali.';
          _isInitialLoading = false;
          _isTableLoading = false;
        });
        return;
      }
      _teacherId = tid;
      _teacherFormattedName = (user?['name'] ?? 'Guru Pengajar').toString();
      _teacherNip = (user?['nip'] ?? '').toString();

      // Muat Tahun Ajaran Aktif, Profil Sekolah (watermark), dan Nama Guru Bergelar secara paralel
      await Future.wait([
        _loadActiveAcademicYear(),
        _loadSchoolAndTeacherMeta(),
      ]);

      // Sinkronkan bulan & tahun pilihan agar sesuai rentang semester aktif (persis Web)
      final months = _availableMonths;
      if (months.isNotEmpty) {
        final hasMatch = months.any((m) => m.month == _selectedMonth && m.year == _selectedYearNum);
        if (!hasMatch) {
          _selectedMonth = months.last.month;
          _selectedYearNum = months.last.year;
        }
      }

      await _refreshAllData();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Gagal memuat data jurnal mengajar ($e).';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isInitialLoading = false);
      }
    }
  }

  Future<void> _loadActiveAcademicYear() async {
    try {
      final res = await ApiService.get(ApiEndpoints.activeAcademicYear);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          _activeAcademicYear = data;
        }
      }
    } catch (e) {
      debugPrint('Info: gagal mengambil academic-years/active: $e');
    }
  }

  Future<void> _loadSchoolAndTeacherMeta() async {
    try {
      final info = await JournalPhotoWatermarkService.fetchSchoolInfo();
      _schoolInfo = info;
    } catch (_) {}

    try {
      final statsRes = await ApiService.get(ApiEndpoints.teacherDashboardStats(_teacherId));
      if (statsRes.statusCode == 200) {
        final data = jsonDecode(statsRes.body);
        final t = data['teacher'] as Map<String, dynamic>?;
        if (t != null) {
          final base = (t['name'] ?? '').toString().trim();
          final front = (t['front_title'] ?? '').toString().trim();
          final back = (t['back_title'] ?? '').toString().trim();
          final sb = StringBuffer();
          if (front.isNotEmpty) sb.write('$front ');
          sb.write(base);
          if (back.isNotEmpty) sb.write(', $back');
          final formatted = sb.toString().trim();
          if (formatted.isNotEmpty) _teacherFormattedName = formatted;
          if (t['nip'] != null && t['nip'].toString().trim().isNotEmpty) {
            _teacherNip = t['nip'].toString().trim();
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _refreshAllData() async {
    await Future.wait([
      _fetchTodayAndPerformance(),
      _fetchMonthlyTableAndStats(),
    ]);
  }

  Future<void> _fetchTodayAndPerformance() async {
    if (_teacherId.isEmpty) return;
    try {
      final results = await Future.wait([
        ApiService.get(ApiEndpoints.teacherJournalTodayStatus(_teacherId, academicYearId: _selectedYearId)),
        ApiService.get(ApiEndpoints.teacherJournalPerformance(_teacherId, academicYearId: _selectedYearId)),
      ]);

      if (results[0].statusCode == 200) {
        final data = jsonDecode(results[0].body);
        if (data is Map<String, dynamic>) {
          _todayStatus = data;
          final sessions = data['sessions'];
          if (sessions is List) {
            for (final s in sessions) {
              if (s is Map<String, dynamic>) {
                final j = s['journal'] as Map<String, dynamic>?;
                final mode = j?['teaching_mode']?.toString();
                if (mode != null && mode.isNotEmpty) {
                  final k = '${s['lesson_id']}_${s['date'] ?? data['date']}';
                  _sessionModes.putIfAbsent(k, () => mode);
                }
              }
            }
          }
        }
      }

      if (results[1].statusCode == 200) {
        final data = jsonDecode(results[1].body);
        if (data is Map<String, dynamic>) {
          _performance = data;
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Error fetchTodayAndPerformance: $e');
    }
  }

  Future<void> _fetchMonthlyTableAndStats() async {
    if (_teacherId.isEmpty) return;
    if (mounted) setState(() => _isTableLoading = true);

    try {
      final results = await Future.wait([
        ApiService.get(
          ApiEndpoints.teacherJournalMonthlyTable(
            _teacherId,
            month: _selectedMonth,
            year: _selectedYearNum,
            academicYearId: _selectedYearId,
            classId: _classFilter,
          ),
        ),
        ApiService.get(
          ApiEndpoints.teacherJournalMonthlyStats(
            _teacherId,
            month: _selectedMonth,
            year: _selectedYearNum,
            academicYearId: _selectedYearId,
            classId: _classFilter,
          ),
        ),
      ]);

      if (results[0].statusCode == 200) {
        final data = jsonDecode(results[0].body);
        if (data is Map<String, dynamic>) {
          _monthlyTableData = data;
          final sessions = data['sessions'];
          if (sessions is List) {
            for (final s in sessions) {
              if (s is Map<String, dynamic>) {
                final j = s['journal'] as Map<String, dynamic>?;
                final mode = j?['teaching_mode']?.toString();
                if (mode != null && mode.isNotEmpty) {
                  final k = '${s['lesson_id']}_${s['date']}';
                  _sessionModes[k] = mode;
                }
              }
            }
          }
        }
      }

      if (results[1].statusCode == 200) {
        final data = jsonDecode(results[1].body);
        if (data is Map<String, dynamic>) {
          _monthlyStats = data;
        }
      }
    } catch (e) {
      debugPrint('Error fetchMonthlyTableAndStats: $e');
    } finally {
      if (mounted) setState(() => _isTableLoading = false);
    }
  }

  // Helper Cek Status Sesi (100% Sama Persis Logika Web NextSiak lines 2219-2241)
  bool _sessionHasPhoto(Map<String, dynamic> s) {
    final j = s['journal'] as Map<String, dynamic>?;
    final url = (j?['photo_url'] ?? '').toString().trim();
    return url.isNotEmpty;
  }

  String _getSessionMode(Map<String, dynamic> s) {
    final key = '${s['lesson_id']}_${s['date'] ?? _todayStatus?['date'] ?? ''}';
    if (_sessionModes.containsKey(key)) return _sessionModes[key]!;
    final j = s['journal'] as Map<String, dynamic>?;
    final savedMode = (j?['teaching_mode'] ?? '').toString().trim();
    if (savedMode.isNotEmpty) return savedMode;
    return s['teaching_mode']?.toString() ?? 'tatap_muka';
  }

  bool _sessionHasTopic(Map<String, dynamic> s) {
    final j = s['journal'] as Map<String, dynamic>?;
    if (j == null) return false;
    final topic = (j['topic'] ?? '').toString().trim();
    const defaultTopics = {
      'Kegiatan Pembelajaran Tatap Muka',
      'Penugasan Mandiri Siswa',
      'Digantikan Guru Lain',
      'Pendampingan Guru Pengganti',
    };
    final hasCustomTopic = topic.isNotEmpty && !defaultTopics.contains(topic);
    final hasExtra = (j['method'] ?? '').toString().trim().isNotEmpty ||
        (j['learning_objectives'] ?? '').toString().trim().isNotEmpty ||
        (j['notes'] ?? '').toString().trim().isNotEmpty ||
        (j['activity_summary'] ?? '').toString().trim().isNotEmpty;
    return hasCustomTopic || hasExtra;
  }

  bool _sessionHasAttendance(Map<String, dynamic> s) {
    final j = s['journal'] as Map<String, dynamic>?;
    if (j == null) return false;
    final totalSt = int.tryParse((j['total_students'] ?? 0).toString()) ?? 0;
    if (totalSt > 0) return true;
    final att = j['attendance_data'];
    if (att != null) {
      final str = att.toString().trim();
      if (str.isNotEmpty && str != 'null') return true;
    }
    return false;
  }

  bool _sessionIsCompleted(Map<String, dynamic> s) {
    if (s['is_completed'] == true) return true;
    return _sessionHasPhoto(s) && _sessionHasTopic(s) && _sessionHasAttendance(s);
  }

  List<({String id, String name})> get _uniqueClasses {
    final map = <String, String>{};
    final sessions = (_monthlyTableData?['sessions'] as List<dynamic>?) ?? [];
    for (final s in sessions) {
      if (s is Map<String, dynamic>) {
        final cname = (s['class_name'] ?? '').toString().trim();
        final cid = (s['class_id'] ?? cname).toString().trim();
        if (cname.isNotEmpty) map[cid] = cname;
      }
    }
    return map.entries.map((e) => (id: e.key, name: e.value)).toList();
  }

  List<Map<String, dynamic>> get _filteredSessions {
    final raw = (_monthlyTableData?['sessions'] as List<dynamic>?) ?? [];
    final q = _searchQuery.trim().toLowerCase();

    return raw.whereType<Map<String, dynamic>>().where((s) {
      if (_classFilter != 'all' &&
          s['class_id']?.toString() != _classFilter &&
          s['class_name']?.toString() != _classFilter) {
        return false;
      }
      final completed = _sessionIsCompleted(s);
      if (_statusFilter == 'unfilled' && completed) return false;
      if (_statusFilter == 'completed' && !completed) return false;

      if (q.isNotEmpty) {
        final j = s['journal'] as Map<String, dynamic>?;
        final matchTopic = (j?['topic'] ?? '').toString().toLowerCase().contains(q);
        final matchSubject = (s['subject_name'] ?? '').toString().toLowerCase().contains(q);
        final matchClass = (s['class_name'] ?? '').toString().toLowerCase().contains(q);
        final matchRoom = (s['room'] ?? '').toString().toLowerCase().contains(q);
        final matchDate = (s['date'] ?? '').toString().toLowerCase().contains(q);
        if (!matchTopic && !matchSubject && !matchClass && !matchRoom && !matchDate) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  // ===========================================================================
  // AKSI 1: AMBIL / LIHAT / SIMPAN FOTO BUKTI (LANGKAH WAJIB PERTAMA)
  // ===========================================================================
  Future<void> _handleOpenPhotoAction(Map<String, dynamic> session) async {
    final mode = _getSessionMode(session);
    final j = session['journal'] as Map<String, dynamic>?;
    final existingUrl = (j?['photo_url'] ?? '').toString().trim();

    if (existingUrl.isNotEmpty) {
      final lat = double.tryParse((j?['latitude'] ?? '').toString());
      final lng = double.tryParse((j?['longitude'] ?? '').toString());
      final acc = int.tryParse((j?['location_accuracy'] ?? '').toString()) ?? 0;
      final existingPhoto = _ActivePhotoPayload(
        imageUrl: existingUrl,
        isBase64: false,
        coords: (lat != null && lng != null)
            ? JournalLocationData(
                latitude: lat,
                longitude: lng,
                accuracy: acc,
                address: (j?['location_address'] ?? '').toString(),
              )
            : null,
        displayTimestamp: (j?['captured_at'] ?? j?['date'] ?? '').toString(),
        sqlTimestamp: (j?['captured_at'] ?? '').toString(),
        mode: (j?['teaching_mode'] ?? mode).toString(),
      );
      await _showPhotoPreviewAndSaveModal(session, existingPhoto);
    } else {
      await _triggerPhotoCaptureForSession(session);
    }
  }

  Future<void> _triggerPhotoCaptureForSession(Map<String, dynamic> session) async {
    final mode = _getSessionMode(session);
    if (mode == 'tatap_muka') {
      // TATAP MUKA / MENGAJAR: WAJIB HANYA DARI KAMERA (TANPA GALERI)
      await _captureAndProcessPhoto(session, ImageSource.camera, mode);
    } else {
      // PENUGASAN / DIGANTIKAN: BOLEH PILIH GALERI HP ATAU KAMERA
      final chosenSource = await showDialog<ImageSource>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            mode == 'penugasan'
                                ? 'Unggah Bukti Penugasan Siswa'
                                : 'Unggah Bukti Guru Pengganti',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15.5),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      'Untuk mode ini, bukti dokumentasi boleh diambil dari Galeri HP maupun Kamera.',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFEFF6FF),
                      child: Icon(Icons.photo_library_rounded, color: AppColors.primary),
                    ),
                    title: Text('Pilih dari Galeri HP', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: const Text('Pilih foto bukti atau screenshot dari galeri'),
                    onTap: () => Navigator.pop(ctx, ImageSource.gallery),
                  ),
                  ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFECFDF5),
                      child: Icon(Icons.camera_alt_rounded, color: AppColors.success),
                    ),
                    title: Text('Ambil dari Kamera', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: const Text('Potret bukti dokumentasi secara langsung'),
                    onTap: () => Navigator.pop(ctx, ImageSource.camera),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (chosenSource != null) {
        await _captureAndProcessPhoto(session, chosenSource, mode);
      }
    }
  }

  Future<void> _captureAndProcessPhoto(
    Map<String, dynamic> session,
    ImageSource source,
    String mode,
  ) async {
    // Pengaman ketat: Tatap Muka hanya boleh kamera
    if (mode == 'tatap_muka' && source != ImageSource.camera) {
      _showSnack('Mode Mengajar (Tatap Muka) wajib mengambil foto langsung dari Kamera.', isError: true);
      return;
    }

    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 85,
      );
      if (picked == null) return;

      final rawBytes = await picked.readAsBytes();
      final now = DateTime.now();
      DateTime watermarkDate = now;
      final sessDate = (session['date'] ?? _todayStatus?['date'] ?? '').toString();
      final parts = sessDate.split('-');
      if (parts.length == 3) {
        final yr = int.tryParse(parts[0]);
        final mo = int.tryParse(parts[1]);
        final da = int.tryParse(parts[2]);
        if (yr != null && mo != null && da != null) {
          watermarkDate = DateTime(yr, mo, da, now.hour, now.minute, now.second);
        }
      }

      final sqlTs = JournalPhotoWatermarkService.formatSqlTimestamp(watermarkDate);
      final displayTs = JournalPhotoWatermarkService.formatDisplayTimestamp(watermarkDate);

      if (mode == 'tatap_muka') {
        if (mounted) {
          setState(() {
            _isProcessingPhoto = true;
            _processingMessage = 'Mengambil lokasi GPS & alamat aktual...';
          });
        }

        final gpsResult = await JournalPhotoWatermarkService.captureGPS();

        if (mounted) {
          setState(() {
            _processingMessage = 'Memasang watermark waktu, lokasi & peta mini...';
          });
        }

        final sub = (session['subject_name'] ?? 'Kegiatan Pembelajaran').toString();
        final cls = (session['class_name'] ?? '').toString();
        final subjectClassInfo = cls.isNotEmpty ? '$sub $cls' : sub;

        final watermarkedBytes = await JournalPhotoWatermarkService.applyWatermarkToPhoto(
          rawBytes: rawBytes,
          teacherFormattedName: _teacherFormattedName,
          subjectClassInfo: subjectClassInfo,
          captureDateTime: watermarkDate,
          coords: gpsResult.data,
          schoolInfo: _schoolInfo,
        );

        if (mounted) {
          setState(() {
            _isProcessingPhoto = false;
            _processingMessage = '';
          });
        }

        final payload = _ActivePhotoPayload(
          imageBytes: watermarkedBytes,
          isBase64: true,
          base64DataUri: 'data:image/png;base64,${base64Encode(watermarkedBytes)}',
          coords: gpsResult.data,
          displayTimestamp: displayTs,
          sqlTimestamp: sqlTs,
          gpsWarning: gpsResult.warning,
          mode: mode,
        );
        await _showPhotoPreviewAndSaveModal(session, payload);
      } else {
        // PENUGASAN / DIGANTIKAN: tanpa watermark GPS (persis Web)
        final payload = _ActivePhotoPayload(
          imageBytes: rawBytes,
          isBase64: true,
          base64DataUri: 'data:image/jpeg;base64,${base64Encode(rawBytes)}',
          coords: null,
          displayTimestamp: displayTs,
          sqlTimestamp: sqlTs,
          mode: mode,
        );
        await _showPhotoPreviewAndSaveModal(session, payload);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessingPhoto = false;
          _processingMessage = '';
        });
      }
      _showSnack('Gagal mengambil foto: $e', isError: true);
    }
  }

  /// MODAL 1: Pratinjau Foto & Geotagging + Konfirmasi Simpan ke Server (Persis Web lines 2698-2829)
  Future<void> _showPhotoPreviewAndSaveModal(
    Map<String, dynamic> session,
    _ActivePhotoPayload photo,
  ) async {
    final isPenugasan = photo.mode == 'penugasan';
    final isDigantikan = photo.mode == 'digantikan';
    final headerColor = isPenugasan
        ? const Color(0xFF78350F)
        : (isDigantikan ? const Color(0xFF581C87) : const Color(0xFF0F172A));
    final accentColor = isPenugasan
        ? const Color(0xFFD97706)
        : (isDigantikan ? const Color(0xFF1B3B6F) : AppColors.primary);

    bool isSavingPhoto = false;
    final sub = (session['subject_name'] ?? 'Mapel').toString();
    final cls = (session['class_name'] ?? '-').toString();

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 520,
                  maxHeight: MediaQuery.of(ctx).size.height * 0.86,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header Modal
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
                      decoration: BoxDecoration(
                        color: headerColor,
                      ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isPenugasan
                                      ? 'PRATINJAU BUKTI PENUGASAN SISWA'
                                      : (isDigantikan
                                          ? 'PRATINJAU BUKTI GURU PENGGANTI'
                                          : 'PRATINJAU FOTO & GEOTAGGING'),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '$sub — Kelas $cls',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: isSavingPhoto ? null : () => Navigator.pop(ctx, 'close'),
                          icon: const Icon(Icons.close_rounded, color: Colors.white),
                        ),
                      ],
                    ),
                  ),

                  // Isi Foto + Metadata GPS
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              constraints: const BoxConstraints(maxHeight: 340),
                              color: Colors.black,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  InteractiveViewer(
                                    child: photo.imageBytes != null
                                        ? Image.memory(photo.imageBytes!, fit: BoxFit.contain)
                                        : Image.network(
                                            ApiEndpoints.resolveMediaUrl(photo.imageUrl),
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) => const Padding(
                                              padding: EdgeInsets.all(40),
                                              child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 48),
                                            ),
                                          ),
                                  ),
                                  Positioned(
                                    top: 10,
                                    right: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.72),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.check_circle_rounded, size: 12, color: Color(0xFF34D399)),
                                          const SizedBox(width: 4),
                                          Text(
                                            photo.isBase64
                                                ? (isPenugasan
                                                    ? 'Pratinjau Berkas Tugas'
                                                    : (isDigantikan ? 'Pratinjau Berkas Pengganti' : 'Pratinjau Watermark'))
                                                : 'Tersimpan',
                                            style: GoogleFonts.plusJakartaSans(
                                              color: const Color(0xFF34D399),
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (photo.mode == 'tatap_muka' &&
                              (photo.displayTimestamp != null || photo.coords != null || photo.gpsWarning != null)) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F5F9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (photo.displayTimestamp != null && photo.displayTimestamp!.isNotEmpty)
                                    Row(
                                      children: [
                                        const Icon(Icons.schedule_rounded, size: 14, color: AppColors.primary),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            photo.displayTimestamp!,
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                      ],
                                    ),
                                  if (photo.coords != null) ...[
                                    const SizedBox(height: 6),
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Icon(Icons.location_on_rounded, size: 14, color: AppColors.success),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                photo.coords!.address,
                                                style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600),
                                              ),
                                              Text(
                                                'Lat: ${photo.coords!.latitude.toStringAsFixed(6)}, Lng: ${photo.coords!.longitude.toStringAsFixed(6)}'
                                                '${photo.coords!.accuracy > 0 ? ' • Akurasi ±${photo.coords!.accuracy}m' : ''}',
                                                style: GoogleFonts.jetBrainsMono(fontSize: 10, color: AppColors.textSecondary),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ] else if (photo.gpsWarning != null) ...[
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        const Icon(Icons.location_off_rounded, size: 14, color: AppColors.warning),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            photo.gpsWarning!,
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFFB45309)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Footer Modal
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF9FAFB),
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Row(
                        children: [
                          OutlinedButton(
                            onPressed: isSavingPhoto ? null : () => Navigator.pop(ctx, 'close'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textSecondary,
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: Text(photo.isBase64 ? 'Batal' : 'Tutup', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: isSavingPhoto ? null : () => Navigator.pop(ctx, 'retake'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textPrimary,
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: Icon(isPenugasan ? Icons.upload_rounded : Icons.camera_alt_rounded, size: 15),
                            label: Text(
                              isPenugasan ? 'Unggah Ulang' : 'Ambil Ulang',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (photo.isBase64) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: isSavingPhoto
                                    ? null
                                    : () async {
                                        setModalState(() => isSavingPhoto = true);
                                        final ok = await _savePhotoToBackend(session, photo);
                                        if (!ctx.mounted) return;
                                        if (ok) {
                                          Navigator.pop(ctx, 'saved');
                                        } else {
                                          setModalState(() => isSavingPhoto = false);
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: accentColor,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: isSavingPhoto
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                      )
                                    : const Icon(Icons.check_rounded, size: 16),
                                label: Text(
                                  isSavingPhoto
                                      ? 'Menyimpan...'
                                      : (isPenugasan
                                          ? 'Simpan Tugas'
                                          : (isDigantikan ? 'Simpan Bukti' : 'Simpan Foto')),
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                ),
              ),
            );
          },
        );
      },
    );

    if (action == 'retake') {
      await _triggerPhotoCaptureForSession(session);
    } else if (action == 'saved') {
      await _refreshAllData();
      _showSnack(
        isPenugasan
            ? 'Bukti tugas tersimpan! Tombol Materi dan Daftar Hadir kini aktif.'
            : 'Foto bukti KBM tersimpan! Tombol Materi dan Daftar Hadir kini aktif.',
      );
    }
  }

  Future<bool> _savePhotoToBackend(Map<String, dynamic> session, _ActivePhotoPayload photo) async {
    try {
      final mode = photo.mode;
      final targetDate = (session['date'] ?? _todayStatus?['date'] ?? DateTime.now().toIso8601String().split('T')[0]).toString();

      final payload = <String, dynamic>{
        'lesson_id': session['lesson_id'],
        'teacher_id': int.tryParse(_teacherId) ?? _teacherId,
        'academic_year_id': _selectedYearId ?? 1,
        'date': targetDate,
        'meeting_no': session['meeting_no'] ?? 1,
        if (photo.isBase64 && photo.base64DataUri != null) 'photo_base64': photo.base64DataUri,
        if (!photo.isBase64 && photo.imageUrl != null) 'photo_url': photo.imageUrl,
        'latitude': mode == 'tatap_muka' ? photo.coords?.latitude : null,
        'longitude': mode == 'tatap_muka' ? photo.coords?.longitude : null,
        'location_accuracy': mode == 'tatap_muka' ? photo.coords?.accuracy : null,
        'location_address': mode == 'tatap_muka' ? (photo.coords?.address ?? _schoolInfo.locationName) : null,
        if (mode == 'tatap_muka' && photo.sqlTimestamp != null) 'captured_at': photo.sqlTimestamp,
        'teaching_mode': mode,
        'status': 'completed',
      };

      final res = await ApiService.post(ApiEndpoints.teacherJournalsSubmit, payload);
      if (res.statusCode == 200) {
        return true;
      } else {
        String errMsg = 'Gagal menyimpan foto (Status ${res.statusCode})';
        try {
          final err = jsonDecode(res.body);
          if (err is Map && err['error'] != null) errMsg = err['error'].toString();
        } catch (_) {}
        _showSnack(errMsg, isError: true);
        return false;
      }
    } catch (e) {
      _showSnack('Gagal menyimpan foto: $e', isError: true);
      return false;
    }
  }

  // ===========================================================================
  // AKSI 2: MODAL ISI MATERI JURNAL (TERKUNCI HINGGA FOTO TERUNGGAH — PERSIS WEB)
  // ===========================================================================
  Future<void> _handleOpenJournalModal(Map<String, dynamic> session) async {
    if (!_sessionHasPhoto(session)) {
      _showLockedWarningDialog(
        title: 'Unggah Bukti Terlebih Dahulu',
        message: 'Anda wajib mengambil foto kehadiran kelas atau mengunggah bukti penugasan siswa terlebih dahulu sebelum mengisi materi jurnal.',
      );
      return;
    }

    final mode = _getSessionMode(session);
    final j = session['journal'] as Map<String, dynamic>?;
    final isPenugasan = mode == 'penugasan';
    final isDigantikan = mode == 'digantikan';

    final rawTopic = (j?['topic'] ?? '').toString().trim();
    const placeholders = {
      'Kegiatan Pembelajaran Tatap Muka',
      'Penugasan Mandiri Siswa',
      'Digantikan Guru Lain',
      'Pendampingan Guru Pengganti',
    };
    final initialTopic = (rawTopic.isNotEmpty && !placeholders.contains(rawTopic))
        ? rawTopic
        : (isPenugasan
            ? 'Penugasan Mandiri Siswa'
            : (isDigantikan ? 'Digantikan Guru Lain' : ''));

    String formDate = (session['date'] ?? _todayStatus?['date'] ?? DateTime.now().toIso8601String().split('T')[0]).toString();
    final meetingCtrl = TextEditingController(text: (j?['meeting_no'] ?? session['meeting_no'] ?? 1).toString());
    final topicCtrl = TextEditingController(text: initialTopic);
    final methodCtrl = TextEditingController(text: (j?['method'] ?? j?['learning_objectives'] ?? '').toString());
    final activitiesCtrl = TextEditingController(text: (j?['activity_summary'] ?? '').toString());
    final notesCtrl = TextEditingController(text: (j?['notes'] ?? '').toString());

    final headerColor = isPenugasan
        ? const Color(0xFF78350F)
        : (isDigantikan ? const Color(0xFF581C87) : const Color(0xFF0F172A));
    final btnColor = isPenugasan
        ? const Color(0xFFD97706)
        : (isDigantikan ? const Color(0xFF1B3B6F) : const Color(0xFF059669));

    bool isSaving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 520,
                  maxHeight: MediaQuery.of(ctx).size.height * 0.86,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header Modal 2
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
                      decoration: BoxDecoration(
                        color: headerColor,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    isPenugasan
                                        ? 'AGENDA TUGAS MANDIRI'
                                        : (isDigantikan ? 'JURNAL GURU PENGGANTI' : 'JURNAL PEMBELAJARAN'),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${session['subject_name']} — Kelas ${session['class_name']}'
                                  '${session['room'] != null && session['room'].toString().isNotEmpty ? ' (Ruang ${session['room']})' : ''}',
                                  style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                            icon: const Icon(Icons.close_rounded, color: Colors.white),
                          ),
                        ],
                      ),
                    ),

                    // Body Form (Persis 100% Field Web)
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Baris Tanggal, Pertemuan & Mode
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F5F9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: InkWell(
                                      onTap: () async {
                                        final init = DateTime.tryParse(formDate) ?? DateTime.now();
                                        final picked = await showDatePicker(
                                          context: ctx,
                                          initialDate: init,
                                          firstDate: DateTime(2020),
                                          lastDate: DateTime(2035),
                                        );
                                        if (picked != null) {
                                          String pad(int n) => n.toString().padLeft(2, '0');
                                          setModalState(() {
                                            formDate = '${picked.year}-${pad(picked.month)}-${pad(picked.day)}';
                                          });
                                        }
                                      },
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('TANGGAL', style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                                          const SizedBox(height: 2),
                                          Text(formDate, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('PERTEMUAN KE-', style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                                        SizedBox(
                                          height: 26,
                                          child: TextField(
                                            controller: meetingCtrl,
                                            keyboardType: TextInputType.number,
                                            style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primary),
                                            decoration: const InputDecoration(
                                              isDense: true,
                                              contentPadding: EdgeInsets.symmetric(vertical: 2),
                                              border: UnderlineInputBorder(),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('MODE', style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                                        const SizedBox(height: 2),
                                        Text(
                                          isPenugasan ? 'Penugasan' : (isDigantikan ? 'Digantikan' : 'Mengajar'),
                                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Topik / Pokok Bahasan Materi
                            Text(
                              isPenugasan ? 'Topik / Instruksi Penugasan Siswa *' : 'Topik / Pokok Bahasan Materi *',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: topicCtrl,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: isPenugasan
                                    ? 'Contoh: Mengerjakan LKPD Mandiri Bab 3 No. 1-10 di buku latihan'
                                    : 'Contoh: Operasi Aljabar Linear dan Persamaan Matriks',
                                hintStyle: const TextStyle(fontSize: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Metode Pembelajaran
                            Text(
                              'Metode Pembelajaran',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: methodCtrl,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Contoh: Ceramah Interaktif, Diskusi Kelompok, PBL, Praktik Terbimbing...',
                                hintStyle: const TextStyle(fontSize: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Ringkasan Aktivitas KBM
                            Text(
                              isPenugasan ? 'Petunjuk & Teknis Pengumpulan Tugas' : 'Ringkasan Aktivitas KBM',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: activitiesCtrl,
                              maxLines: 2,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: isPenugasan
                                    ? 'Contoh: Tugas dikumpulkan ke ketua kelas dan diserahkan ke ruang guru.'
                                    : 'Contoh: Pembukaan apersepsi, penyampaian materi inti, latihan soal, refleksi.',
                                hintStyle: const TextStyle(fontSize: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Keterangan / Catatan Tambahan
                            Text(
                              'Keterangan / Catatan Tambahan (Opsional)',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: notesCtrl,
                              maxLines: 2,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Contoh: Seluruh siswa aktif, siswa berhalangan diberikan resume materi...',
                                hintStyle: const TextStyle(fontSize: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Footer Modal 2
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF9FAFB),
                        border: Border(top: BorderSide(color: AppColors.border)),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Row(
                          children: [
                            OutlinedButton(
                              onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                                side: const BorderSide(color: AppColors.border),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: const Text('Batal', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: isSaving
                                    ? null
                                    : () async {
                                        if (topicCtrl.text.trim().isEmpty) {
                                          _showSnack('Topik / pokok bahasan materi wajib diisi!', isError: true);
                                          return;
                                        }
                                        setModalState(() => isSaving = true);
                                        try {
                                          final payload = {
                                            'lesson_id': session['lesson_id'],
                                            'teacher_id': int.tryParse(_teacherId) ?? _teacherId,
                                            'academic_year_id': _selectedYearId ?? 1,
                                            'date': formDate,
                                            'meeting_no': int.tryParse(meetingCtrl.text.trim()) ?? 1,
                                            'topic': topicCtrl.text.trim(),
                                            'method': methodCtrl.text.trim(),
                                            'learning_objectives': methodCtrl.text.trim(),
                                            'activity_summary': activitiesCtrl.text.trim(),
                                            'notes': notesCtrl.text.trim(),
                                            'teaching_mode': mode,
                                          };
                                          final res = await ApiService.post(ApiEndpoints.teacherJournalsSubmit, payload);
                                          if (!ctx.mounted) return;
                                          if (res.statusCode == 200) {
                                            Navigator.pop(ctx, true);
                                          } else {
                                            final err = jsonDecode(res.body);
                                            _showSnack(err['error']?.toString() ?? 'Gagal menyimpan materi.', isError: true);
                                            setModalState(() => isSaving = false);
                                          }
                                        } catch (e) {
                                          if (!ctx.mounted) return;
                                          _showSnack('Terjadi kesalahan: $e', isError: true);
                                          setModalState(() => isSaving = false);
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: btnColor,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: isSaving
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                      )
                                    : const Icon(Icons.check_circle_outline_rounded, size: 17),
                                label: Text(
                                  isSaving
                                      ? 'Menyimpan...'
                                      : (isPenugasan
                                          ? 'Simpan Agenda Tugas'
                                          : (isDigantikan ? 'Simpan Catatan Pengganti' : 'Simpan Jurnal Materi')),
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    meetingCtrl.dispose();
    topicCtrl.dispose();
    methodCtrl.dispose();
    activitiesCtrl.dispose();
    notesCtrl.dispose();

    if (saved == true) {
      await _refreshAllData();
      _showSnack('Jurnal materi pembelajaran berhasil disimpan!');
    }
  }

  // ===========================================================================
  // AKSI 3: MODAL PRESENSI DAFTAR HADIR SISWA (TERKUNCI HINGGA FOTO TERUNGGAH)
  // Menggunakan GET /list/students?class_id={session.class_id}&academic_year_id={ay}
  // sehingga data siswa 100% sesuai dengan kelas yang diajar!
  // ===========================================================================
  Future<void> _handleOpenAttendanceModal(Map<String, dynamic> session) async {
    if (!_sessionHasPhoto(session)) {
      _showLockedWarningDialog(
        title: 'Ambil Foto Terlebih Dahulu',
        message: 'Anda wajib mengambil foto dokumentasi terlebih dahulu sebelum mengisi daftar hadir siswa.',
      );
      return;
    }

    final classId = int.tryParse((session['class_id'] ?? '').toString());
    if (classId == null) {
      _showSnack('ID kelas tidak ditemukan pada sesi ini.', isError: true);
      return;
    }

    final j = session['journal'] as Map<String, dynamic>?;
    final existingMap = <int, String>{};
    if (j?['attendance_data'] != null) {
      try {
        dynamic parsed = j!['attendance_data'];
        if (parsed is String && parsed.trim().isNotEmpty) {
          parsed = jsonDecode(parsed);
        }
        if (parsed is List) {
          for (final item in parsed) {
            if (item is Map) {
              final sid = int.tryParse((item['student_id'] ?? item['id'] ?? '').toString());
              final st = (item['status'] ?? 'H').toString();
              if (sid != null) existingMap[sid] = st;
            }
          }
        }
      } catch (_) {}
    }

    List<Map<String, dynamic>> students = [];
    bool isLoadingStudents = true;
    bool isSaving = false;
    bool didTriggerLoad = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!didTriggerLoad) {
              didTriggerLoad = true;
              Future(() async {
                try {
                  final sessionDate = (session['date'] ?? '').toString();
                  final res = await ApiService.get(
                    ApiEndpoints.classStudents(
                      classId,
                      academicYearId: _selectedYearId,
                      date: sessionDate.isNotEmpty ? sessionDate : null,
                    ),
                  );
                  if (res.statusCode == 200) {
                    final decoded = jsonDecode(res.body);
                    final list = decoded is List ? decoded : <dynamic>[];
                    students = list.whereType<Map<String, dynamic>>().map((s) {
                      final sid = int.tryParse((s['id'] ?? '').toString()) ?? 0;
                      final isPkl = s['is_pkl'] == true;
                      return {
                        'student_id': sid,
                        'name': (s['name'] ?? 'Siswa').toString(),
                        'nis': (s['studentId'] ?? s['nis'] ?? '-').toString(),
                        'status': existingMap[sid] ?? (isPkl ? 'D' : 'H'),
                        'is_pkl': isPkl,
                      };
                    }).toList();
                  }
                } catch (e) {
                  debugPrint('Error loading students for class $classId: $e');
                } finally {
                  if (ctx.mounted) {
                    setModalState(() => isLoadingStudents = false);
                  }
                }
              });
            }

            final presentCount = students.where((s) => s['status'] == 'H').length;
            final sickCount = students.where((s) => s['status'] == 'S').length;
            final permitCount = students.where((s) => s['status'] == 'I').length;
            final dispenCount = students.where((s) => s['status'] == 'D').length;
            final absentCount = students.where((s) => s['status'] == 'A').length;

            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 520,
                  maxHeight: MediaQuery.of(ctx).size.height * 0.86,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header Modal 3
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
                      decoration: const BoxDecoration(
                        color: Color(0xFF0F172A),
                      ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1B3B6F).withValues(alpha: 0.28),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFC084FC).withValues(alpha: 0.4)),
                                ),
                                child: Text(
                                  'DAFTAR HADIR SISWA',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: const Color(0xFFD3DCEB),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'Presensi Kelas ${session['class_name']}'
                                '${session['room'] != null && session['room'].toString().isNotEmpty ? ' • Ruang ${session['room']}' : ''}',
                                style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                          icon: const Icon(Icons.close_rounded, color: Colors.white),
                        ),
                      ],
                    ),
                  ),

                  // Ringkasan & Tombol Set Semua Hadir
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Total ${students.length} Siswa Terdaftar',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                            ),
                            OutlinedButton.icon(
                              onPressed: students.isEmpty
                                  ? null
                                  : () {
                                      setModalState(() {
                                        for (final s in students) {
                                          s['status'] = s['is_pkl'] == true ? 'D' : 'H';
                                        }
                                      });
                                    },
                              style: OutlinedButton.styleFrom(
                                backgroundColor: const Color(0xFFECFDF5),
                                foregroundColor: const Color(0xFF047857),
                                side: const BorderSide(color: Color(0xFFA7F3D0)),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                minimumSize: Size.zero,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              icon: const Icon(Icons.done_all_rounded, size: 15),
                              label: const Text('Set Semua Hadir', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        // 5 Counter Cards (H, S, I, D, A)
                        Row(
                          children: [
                            _buildAttendanceMiniCounter('Hadir', presentCount, const Color(0xFF059669), const Color(0xFFECFDF5)),
                            const SizedBox(width: 6),
                            _buildAttendanceMiniCounter('Sakit', sickCount, const Color(0xFFD97706), const Color(0xFFFFFBEB)),
                            const SizedBox(width: 6),
                            _buildAttendanceMiniCounter('Izin', permitCount, const Color(0xFF1B3B6F), const Color(0xFFEFF6FF)),
                            const SizedBox(width: 6),
                            _buildAttendanceMiniCounter('Dispen', dispenCount, const Color(0xFF1B3B6F), const Color(0xFFEEF2F8)),
                            const SizedBox(width: 6),
                            _buildAttendanceMiniCounter('Alpa', absentCount, const Color(0xFFE11D48), const Color(0xFFFFF1F2)),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Daftar Siswa
                  Flexible(
                    child: isLoadingStudents
                        ? const Padding(
                            padding: EdgeInsets.all(36),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : students.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(16),
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFFDE68A)),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Belum Ada Data Siswa di Kelas Ini',
                                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: const Color(0xFF78350F)),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Daftar siswa untuk rombel ini belum terdaftar di sistem. Anda tetap dapat menekan tombol Simpan Daftar Hadir di bawah untuk mencatat kehadiran nihil (0 siswa) agar jurnal dinyatakan lengkap.',
                                        textAlign: TextAlign.center,
                                        style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF92400E)),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                                shrinkWrap: true,
                                itemCount: students.length,
                                separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                itemBuilder: (_, idx) {
                                  final st = students[idx];
                                  final curStatus = st['status'] as String;
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 24,
                                          child: Text(
                                            '${idx + 1}.',
                                            style: GoogleFonts.jetBrainsMono(fontSize: 11, color: AppColors.textMuted),
                                          ),
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      st['name'] as String,
                                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600, fontSize: 12.5, color: AppColors.textPrimary),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  if (st['is_pkl'] == true) ...[
                                                    const SizedBox(width: 5),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFFF3E8FF),
                                                        borderRadius: BorderRadius.circular(99),
                                                        border: Border.all(color: const Color(0xFFD8B4FE)),
                                                      ),
                                                      child: Text(
                                                        'PKL',
                                                        style: GoogleFonts.plusJakartaSans(
                                                          fontSize: 9,
                                                          fontWeight: FontWeight.w800,
                                                          color: const Color(0xFF7E22CE),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              Text(
                                                'NIS: ${st['nis']}',
                                                style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Row(
                                          children: ['H', 'S', 'I', 'D', 'A'].map((code) {
                                            final selected = curStatus == code;
                                            final color = code == 'H'
                                                ? const Color(0xFF059669)
                                                : code == 'S'
                                                    ? const Color(0xFFF59E0B)
                                                    : code == 'I'
                                                        ? const Color(0xFF1B3B6F)
                                                        : code == 'D'
                                                            ? const Color(0xFF1B3B6F)
                                                            : const Color(0xFFE11D48);
                                            return InkWell(
                                              onTap: () => setModalState(() => st['status'] = code),
                                              borderRadius: BorderRadius.circular(7),
                                              child: Container(
                                                margin: const EdgeInsets.only(left: 4),
                                                width: 29,
                                                height: 29,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: selected ? color : const Color(0xFFF1F5F9),
                                                  borderRadius: BorderRadius.circular(7),
                                                ),
                                                child: Text(
                                                  code,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: selected ? Colors.white : const Color(0xFF64748B),
                                                  ),
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                  ),

                  // Footer Modal 3
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF9FAFB),
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Row(
                        children: [
                          OutlinedButton(
                            onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textSecondary,
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: const Text('Batal', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: (isSaving || isLoadingStudents)
                                  ? null
                                  : () async {
                                      setModalState(() => isSaving = true);
                                      try {
                                        final targetDate = (session['date'] ?? _todayStatus?['date'] ?? DateTime.now().toIso8601String().split('T')[0]).toString();
                                        final payload = {
                                          'lesson_id': session['lesson_id'],
                                          'teacher_id': int.tryParse(_teacherId) ?? _teacherId,
                                          'academic_year_id': _selectedYearId ?? 1,
                                          'date': targetDate,
                                          'total_students': students.length,
                                          'present_count': presentCount,
                                          'sick_count': sickCount,
                                          'permit_count': permitCount,
                                          'dispensation_count': dispenCount,
                                          'absent_count': absentCount,
                                          'attendance_data': students,
                                          'teaching_mode': _getSessionMode(session),
                                        };
                                        final res = await ApiService.post(ApiEndpoints.teacherJournalsSubmit, payload);
                                        if (!ctx.mounted) return;
                                        if (res.statusCode == 200) {
                                          Navigator.pop(ctx, true);
                                        } else {
                                          final err = jsonDecode(res.body);
                                          _showSnack(err['error']?.toString() ?? 'Gagal menyimpan daftar hadir.', isError: true);
                                          setModalState(() => isSaving = false);
                                        }
                                      } catch (e) {
                                        if (!ctx.mounted) return;
                                        _showSnack('Terjadi kesalahan: $e', isError: true);
                                        setModalState(() => isSaving = false);
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1B3B6F),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: isSaving
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.check_circle_outline_rounded, size: 17),
                              label: Text(
                                isSaving ? 'Menyimpan...' : 'Simpan Daftar Hadir',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      await _refreshAllData();
      _showSnack('Daftar hadir ${students.length} siswa berhasil disimpan!');
    }
  }

  // ===========================================================================
  // AKSI 4: MODAL DETAIL JURNAL LENGKAP (PERSIS MODAL 4 WEB)
  // ===========================================================================
  void _showJournalDetailModal(Map<String, dynamic> session) {
    final j = session['journal'] as Map<String, dynamic>?;
    if (j == null) return;
    final photoUrl = (j['photo_url'] ?? '').toString().trim();
    final mode = (j['teaching_mode'] ?? 'tatap_muka').toString();

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F172A),
                ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('DETAIL JURNAL PEMBELAJARAN', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: const Color(0xFF38BDF8))),
                        const SizedBox(height: 4),
                        Text(
                          '${session['subject_name']} — Kelas ${session['class_name']}',
                          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (photoUrl.isNotEmpty) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          constraints: const BoxConstraints(maxHeight: 240),
                          width: double.infinity,
                          color: Colors.black,
                          child: InteractiveViewer(
                            child: Image.network(
                              ApiEndpoints.resolveMediaUrl(photoUrl),
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Padding(
                                padding: EdgeInsets.all(32),
                                child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 42),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F5F9),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _buildDetailMeta('TANGGAL', _formatLongDateIndo(j['date']?.toString())),
                          _buildDetailMeta('PERTEMUAN', '#${j['meeting_no'] ?? 1}'),
                          _buildDetailMeta(
                            'MODE',
                            mode == 'penugasan' ? 'Penugasan' : (mode == 'digantikan' ? 'Digantikan' : 'Mengajar'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildDetailBlock('TOPIK MATERI', (j['topic'] ?? '-').toString(), bold: true),
                    if ((j['method'] ?? j['learning_objectives'] ?? '').toString().trim().isNotEmpty)
                      _buildDetailBlock('METODE PEMBELAJARAN', (j['method'] ?? j['learning_objectives']).toString()),
                    if ((j['activity_summary'] ?? '').toString().trim().isNotEmpty)
                      _buildDetailBlock('RINGKASAN KEGIATAN', j['activity_summary'].toString()),
                    if ((j['notes'] ?? '').toString().trim().isNotEmpty)
                      _buildDetailBlock('KETERANGAN TAMBAHAN', j['notes'].toString()),
                    if ((j['location_address'] ?? '').toString().trim().isNotEmpty)
                      _buildDetailBlock(
                        'LOKASI & WAKTU FOTO',
                        '${j['location_address']}'
                        '${j['captured_at'] != null ? '\nWaktu: ${j['captured_at']}' : ''}',
                      ),
                    const SizedBox(height: 4),
                    Text('REKAP PRESENSI SISWA', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _buildAttendanceMiniCounter('Hadir', int.tryParse('${j['present_count'] ?? 0}') ?? 0, const Color(0xFF059669), const Color(0xFFECFDF5)),
                        const SizedBox(width: 6),
                        _buildAttendanceMiniCounter('Sakit', int.tryParse('${j['sick_count'] ?? 0}') ?? 0, const Color(0xFFD97706), const Color(0xFFFFFBEB)),
                        const SizedBox(width: 6),
                        _buildAttendanceMiniCounter('Izin', int.tryParse('${j['permit_count'] ?? 0}') ?? 0, const Color(0xFF1B3B6F), const Color(0xFFEFF6FF)),
                        const SizedBox(width: 6),
                        _buildAttendanceMiniCounter('Dispen', int.tryParse('${j['dispensation_count'] ?? 0}') ?? 0, const Color(0xFF1B3B6F), const Color(0xFFEEF2F8)),
                        const SizedBox(width: 6),
                        _buildAttendanceMiniCounter('Alpa', int.tryParse('${j['absent_count'] ?? 0}') ?? 0, const Color(0xFFE11D48), const Color(0xFFFFF1F2)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // AKSI 5: HAPUS JURNAL (PERSIS WEB)
  // ===========================================================================
  Future<void> _handleDeleteJournal(int journalId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Hapus Jurnal Pembelajaran?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: const Text('Data jurnal dan dokumentasi yang telah tersimpan akan dihapus permanen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Hapus', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final res = await ApiService.delete(ApiEndpoints.teacherJournalDelete(journalId));
      if (res.statusCode == 200) {
        await _refreshAllData();
        _showSnack('Jurnal berhasil dihapus.');
      } else {
        final d = jsonDecode(res.body);
        _showSnack(d['error']?.toString() ?? 'Gagal menghapus jurnal.', isError: true);
      }
    } catch (e) {
      _showSnack('Gagal menghapus jurnal: $e', isError: true);
    }
  }

  void _showLockedWarningDialog({required String title, required String message}) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, color: AppColors.warning, size: 22),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15))),
          ],
        ),
        content: Text(message, style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary)),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Mengerti', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.danger : AppColors.success,
        content: Text(msg),
      ),
    );
  }

  double _asDouble(dynamic v, [double fallback = 0.0]) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? fallback;
  }

  int _asInt(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  @override
  Widget build(BuildContext context) {
    final months = _availableMonths;
    final filtered = _filteredSessions;

    // Statistik 4 Kartu (Persis Web lines 1831-2014)
    final totalPct = _monthlyStats != null
        ? _asDouble(_monthlyStats!['total_percentage'])
        : _asDouble(_performance?['performance_percentage'], 100.0);
    final completedTotal = _monthlyStats != null
        ? _asInt(_monthlyStats!['completed_total'])
        : _asInt(_performance?['total_completed_sessions'],
            _asInt(_performance?['completed_sessions']) + _asInt(_performance?['assignment_sessions']));
    final dueSessions = _monthlyStats != null
        ? _asInt(_monthlyStats!['due_sessions'])
        : _asInt(_performance?['due_sessions']);

    final tmPct = _monthlyStats != null
        ? _asDouble(_monthlyStats!['tatap_muka_percentage'])
        : _asDouble(_performance?['tatap_muka_percentage']);
    final tmCount = _monthlyStats != null
        ? _asInt(_monthlyStats!['completed_tatap_muka'])
        : _asInt(_performance?['completed_sessions']);

    final tugasPct = _monthlyStats != null
        ? _asDouble(_monthlyStats!['penugasan_percentage'])
        : _asDouble(_performance?['assignment_percentage']);
    final tugasCount = _monthlyStats != null
        ? _asInt(_monthlyStats!['completed_penugasan'])
        : _asInt(_performance?['assignment_sessions']);

    final totalSessions = _asInt(_monthlyTableData?['total_sessions']);
    final unfilledSessions = _asInt(_monthlyTableData?['unfilled_sessions']);
    final completedSessions = _asInt(_monthlyTableData?['completed_sessions']);

    final isHoliday = _todayStatus?['is_holiday'] == true && _todayStatus?['holiday_info'] != null;
    final holidayInfo = _todayStatus?['holiday_info'] as Map<String, dynamic>?;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: Colors.white,
            foregroundColor: AppColors.textPrimary,
            elevation: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Jurnal Mengajar Guru',
                  style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
                ),
                Text(
                  _teacherNip.isNotEmpty ? '$_teacherFormattedName • NIP $_teacherNip' : _teacherFormattedName,
                  style: GoogleFonts.plusJakartaSans(color: AppColors.textMuted, fontSize: 10.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
                onPressed: _refreshAllData,
                tooltip: 'Muat ulang',
              ),
            ],
          ),
          body: _isInitialLoading
              ? const Center(child: CircularProgressIndicator())
              : _errorMessage != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 48),
                            const SizedBox(height: 12),
                            Text(_errorMessage!, textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary, fontSize: 13)),
                            const SizedBox(height: 16),
                            ElevatedButton.icon(
                              onPressed: _initScreen,
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                              icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 16),
                              label: const Text('Coba Lagi', style: TextStyle(color: Colors.white)),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _refreshAllData,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          // 0. Kartu Pengaturan Pengingat Isi Jurnal Mengajar
                          _buildJournalReminderCard(),

                          // 1. 4 KARTU STATISTIK RINGKAS & EFISIEN (TANPA RUANG KOSONG BERLEBIH)
                          Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildStatCard(
                                      label: 'KETERLAKSANAAN',
                                      value: '${totalPct.toStringAsFixed(1)}%',
                                      subtitle: '$completedTotal/$dueSessions sesi',
                                      progress: (totalPct / 100).clamp(0.0, 1.0),
                                      color: AppColors.primary,
                                      icon: Icons.pie_chart_outline_rounded,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _buildStatCard(
                                      label: 'TATAP MUKA',
                                      value: '${tmPct.toStringAsFixed(1)}%',
                                      subtitle: '$tmCount sesi TM',
                                      progress: (tmPct / 100).clamp(0.0, 1.0),
                                      color: const Color(0xFF1B3B6F),
                                      icon: Icons.co_present_rounded,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildStatCard(
                                      label: 'PENUGASAN',
                                      value: '${tugasPct.toStringAsFixed(1)}%',
                                      subtitle: '$tugasCount tugas',
                                      progress: (tugasPct / 100).clamp(0.0, 1.0),
                                      color: const Color(0xFFD97706),
                                      icon: Icons.assignment_outlined,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _buildStatCard(
                                      label: 'JURNAL TERISI',
                                      value: '$completedTotal Sesi',
                                      subtitle: 'TM:$tmCount • Tg:$tugasCount',
                                      progress: dueSessions > 0 ? (completedTotal / dueSessions).clamp(0.0, 1.0) : 1.0,
                                      color: const Color(0xFF059669),
                                      icon: Icons.check_circle_outline_rounded,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          // 2. BANNER HARI LIBUR KBM (BILA ADA)
                          if (isHoliday && holidayInfo != null) ...[
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.event_busy_rounded, color: Color(0xFFD97706), size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Hari Ini (${_todayStatus?['day_name'] ?? '-'}): ${holidayInfo['title'] ?? 'Libur KBM'}',
                                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5, color: const Color(0xFF78350F)),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          (holidayInfo['description'] ?? 'KBM hari ini ditiadakan sehingga tidak wajib mengisi jurnal.').toString(),
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF92400E)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],

                          // 3. KARTU FILTER TABEL JURNAL PEMBELAJARAN (BULAN, KELAS, STATUS, CARI)
                          Container(
                            padding: const EdgeInsets.all(14),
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
                                    Text(
                                      'Daftar Jurnal Pembelajaran',
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.textPrimary),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: const Color(0xFFBFDBFE)),
                                      ),
                                      child: Text(
                                        '${_monthNamesIndo[_selectedMonth - 1]} $_selectedYearNum',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.primary),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Urutan tanggal terbaru s.d. hari ini. Wajib unggah bukti foto terlebih dahulu untuk membuka Materi & Daftar Hadir.',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                                ),
                                const SizedBox(height: 12),

                                // Dropdown Bulan & Filter Kelas
                                Row(
                                  children: [
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF3F5F9),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: AppColors.border),
                                        ),
                                        child: DropdownButtonHideUnderline(
                                          child: DropdownButton<String>(
                                            value: '${_selectedMonth}_$_selectedYearNum',
                                            isExpanded: true,
                                            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                            items: months
                                                .map((m) => DropdownMenuItem(
                                                      value: '${m.month}_${m.year}',
                                                      child: Text('${m.label} ${m.year}', overflow: TextOverflow.ellipsis),
                                                    ))
                                                .toList(),
                                            onChanged: (val) {
                                              if (val == null) return;
                                              final p = val.split('_');
                                              setState(() {
                                                _selectedMonth = int.parse(p[0]);
                                                _selectedYearNum = int.parse(p[1]);
                                              });
                                              _fetchMonthlyTableAndStats();
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF3F5F9),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: AppColors.border),
                                        ),
                                        child: DropdownButtonHideUnderline(
                                          child: DropdownButton<String>(
                                            value: _uniqueClasses.any((c) => c.id == _classFilter) ? _classFilter : 'all',
                                            isExpanded: true,
                                            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                            items: [
                                              const DropdownMenuItem(value: 'all', child: Text('Semua Kelas')),
                                              ..._uniqueClasses.map(
                                                (c) => DropdownMenuItem(
                                                  value: c.id,
                                                  child: Text('Kelas ${c.name}', overflow: TextOverflow.ellipsis),
                                                ),
                                              ),
                                            ],
                                            onChanged: (val) {
                                              if (val == null) return;
                                              setState(() => _classFilter = val);
                                              _fetchMonthlyTableAndStats();
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),

                                // Tabs Filter Status (Semua / Belum Diisi / Sudah Diisi)
                                Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      _buildStatusTab('Semua ($totalSessions)', 'all', AppColors.primary),
                                      _buildStatusTab('Belum ($unfilledSessions)', 'unfilled', const Color(0xFFB45309)),
                                      _buildStatusTab('Sudah ($completedSessions)', 'completed', const Color(0xFF047857)),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // Search Box
                                TextField(
                                  controller: _searchController,
                                  onChanged: (v) => setState(() => _searchQuery = v),
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                                  decoration: InputDecoration(
                                    hintText: 'Cari materi, mapel, kelas, tanggal...',
                                    hintStyle: const TextStyle(fontSize: 12),
                                    prefixIcon: const Icon(Icons.search_rounded, size: 18, color: AppColors.textMuted),
                                    suffixIcon: _searchQuery.isNotEmpty
                                        ? IconButton(
                                            icon: const Icon(Icons.close_rounded, size: 16),
                                            onPressed: () {
                                              _searchController.clear();
                                              setState(() => _searchQuery = '');
                                            },
                                          )
                                        : null,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(color: AppColors.border),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),

                          // 4. DAFTAR SESI JURNAL BULANAN (PERSIS BARIS TABEL WEB)
                          if (_isTableLoading)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 40),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (filtered.isEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Column(
                                children: [
                                  Icon(Icons.menu_book_rounded, size: 44, color: Colors.grey.shade400),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Tidak Ada Sesi Jurnal yang Ditemukan',
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Tidak ada sesi mengajar pada bulan ${_monthNamesIndo[_selectedMonth - 1]} $_selectedYearNum dengan filter yang dipilih.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...List.generate(filtered.length, (idx) => _buildSessionCard(filtered[idx], idx)),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
        ),

        // Full-Screen Processing Overlay saat mengambil GPS & memasang Watermark
        if (_isProcessingPhoto)
          Container(
            color: Colors.black.withValues(alpha: 0.65),
            alignment: Alignment.center,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    _processingMessage.isNotEmpty ? _processingMessage : 'Memproses foto & lokasi GPS...',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Mohon tunggu sebentar hingga watermark waktu, lokasi, dan peta mini selesai dibuat.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSessionCard(Map<String, dynamic> s, int idx) {
    final hasPhoto = _sessionHasPhoto(s);
    final hasTopic = _sessionHasTopic(s);
    final hasAttendance = _sessionHasAttendance(s);
    final isCompleted = _sessionIsCompleted(s);
    final isToday = s['is_today'] == true;
    final currentMode = _getSessionMode(s);
    final isPenugasan = currentMode == 'penugasan';
    final isDigantikan = currentMode == 'digantikan';

    final j = s['journal'] as Map<String, dynamic>?;
    final dateStr = (s['date'] ?? '').toString();
    final subject = (s['subject_name'] ?? 'Mata Pelajaran').toString();
    final cls = (s['class_name'] ?? '-').toString();
    final room = (s['room'] ?? '').toString().trim();
    final startTime = (s['start_time'] ?? '-').toString();
    final endTime = (s['end_time'] ?? '-').toString();
    final jp = s['credit_hours'] ?? 2;
    final meetingNo = j?['meeting_no'] ?? s['meeting_no'] ?? 1;

    final totalSt = _asInt(j?['total_students'], _asInt(s['total_class_students']));
    final presentSt = _asInt(j?['present_count']);
    final sickSt = _asInt(j?['sick_count']);
    final permitSt = _asInt(j?['permit_count']);
    final dispenSt = _asInt(j?['dispensation_count']);
    final absentSt = _asInt(j?['absent_count']);

    final cardBg = isToday
        ? const Color(0xFFF0F7FF)
        : (!isCompleted ? const Color(0xFFFFFDF7) : Colors.white);
    final cardBorder = isToday
        ? AppColors.primary.withValues(alpha: 0.45)
        : (isCompleted ? AppColors.success.withValues(alpha: 0.35) : AppColors.border);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Baris 1: Tanggal, Badge Hari Ini, Status Lengkap / Belum Lengkap
          Row(
            children: [
              Text(
                '#${idx + 1}',
                style: GoogleFonts.jetBrainsMono(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textMuted),
              ),
              const SizedBox(width: 6),
              Text(
                _formatShortDateIndo(dateStr),
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
              ),
              if (isToday) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(5)),
                  child: const Text('Hari Ini', style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold)),
                ),
              ],
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isCompleted ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: isCompleted ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isCompleted ? Icons.check_circle_rounded : Icons.schedule_rounded,
                      size: 11,
                      color: isCompleted ? const Color(0xFF047857) : const Color(0xFFB45309),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isCompleted ? 'Lengkap' : 'Belum Lengkap',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: isCompleted ? const Color(0xFF047857) : const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Baris 2: Mapel, Kelas, Ruang, Jam, Pertemuan
          Text(
            subject,
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildSmallTag('Kelas $cls', const Color(0xFFF1F5F9), const Color(0xFF334155)),
              if (room.isNotEmpty) _buildSmallTag('Ruang $room', const Color(0xFFECFDF5), const Color(0xFF047857)),
              _buildSmallTag('$startTime - $endTime ($jp JP)', const Color(0xFFEFF6FF), AppColors.primary),
              _buildSmallTag('Pertemuan #$meetingNo', const Color(0xFFEEF2F8), const Color(0xFF1A2B4C)),
            ],
          ),
          const SizedBox(height: 10),

          // Baris 3: Mode Pembelajaran (Dropdown jika belum lengkap, Badge jika sudah lengkap — Persis Web)
          if (!isCompleted)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: isPenugasan
                    ? const Color(0xFFFFFBEB)
                    : (isDigantikan ? const Color(0xFFFAF5FF) : const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isPenugasan
                      ? const Color(0xFFFCD34D)
                      : (isDigantikan ? const Color(0xFFD8B4FE) : const Color(0xFF93C5FD)),
                ),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: currentMode,
                  isExpanded: true,
                  isDense: true,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isPenugasan
                        ? const Color(0xFF78350F)
                        : (isDigantikan ? const Color(0xFF581C87) : const Color(0xFF1A2B4C)),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'tatap_muka', child: Text('🏫 Mengajar (Tatap Muka — Wajib Kamera + GPS)')),
                    DropdownMenuItem(value: 'penugasan', child: Text('📝 Penugasan (Boleh Galeri / Kamera)')),
                    DropdownMenuItem(value: 'digantikan', child: Text('👥 Digantikan Guru Lain (Boleh Galeri / Kamera)')),
                  ],
                  onChanged: (newMode) {
                    if (newMode == null) return;
                    final key = '${s['lesson_id']}_$dateStr';
                    setState(() {
                      _sessionModes[key] = newMode;
                    });
                  },
                ),
              ),
            )
          else
            _buildSmallTag(
              isPenugasan ? '📝 Penugasan' : (isDigantikan ? '👥 Digantikan' : '🏫 Mengajar'),
              isPenugasan
                  ? const Color(0xFFFFFBEB)
                  : (isDigantikan ? const Color(0xFFFAF5FF) : const Color(0xFFEFF6FF)),
              isPenugasan
                  ? const Color(0xFF92400E)
                  : (isDigantikan ? const Color(0xFF6B21A8) : const Color(0xFF1A2B4C)),
            ),

          // Baris 4: Ringkasan Materi, Presensi, Bukti Foto (Persis Kolom 5, 6, 7 Tabel Web)
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Materi
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 66,
                      child: Text('Materi:', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted)),
                    ),
                    Expanded(
                      child: hasTopic
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (j?['topic'] ?? '-').toString(),
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if ((j?['method'] ?? j?['learning_objectives'] ?? '').toString().trim().isNotEmpty)
                                  Text(
                                    'Metode: ${j?['method'] ?? j?['learning_objectives']}',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textSecondary),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            )
                          : Text('Belum diisi', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontStyle: FontStyle.italic, color: AppColors.textMuted)),
                    ),
                  ],
                ),
                const Divider(height: 12, color: Color(0xFFF1F5F9)),
                // Presensi & Foto
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          SizedBox(
                            width: 66,
                            child: Text('Presensi:', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted)),
                          ),
                          Expanded(
                            child: hasAttendance
                                ? Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        totalSt == 0 ? '0/0 (Nihil)' : '$presentSt/$totalSt Hadir',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: const Color(0xFF1B3B6F)),
                                      ),
                                      if (totalSt > 0)
                                        Text(
                                          'S:$sickSt  I:$permitSt  D:$dispenSt  A:$absentSt',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 10,
                                            color: absentSt > 0 ? AppColors.danger : AppColors.textSecondary,
                                          ),
                                        ),
                                    ],
                                  )
                                : Text('Belum absen', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontStyle: FontStyle.italic, color: AppColors.textMuted)),
                          ),
                        ],
                      ),
                    ),
                    if (hasPhoto)
                      InkWell(
                        onTap: () => _handleOpenPhotoAction(s),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F9FF),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFBAE6FD)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.visibility_outlined, size: 13, color: Color(0xFF0369A1)),
                              const SizedBox(width: 4),
                              Text('Lihat Foto', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF0369A1))),
                            ],
                          ),
                        ),
                      )
                    else
                      Text('Belum foto', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontStyle: FontStyle.italic, color: AppColors.textMuted)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Baris 5: AKSI PENGISIAN (3 LANGKAH PERSIS WEB — FOTO DULU BARU MATERI & HADIR TERBUKA!)
          if (!isCompleted)
            Row(
              children: [
                // TOMBOL 1: FOTO / TUGAS / BUKTI
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _handleOpenPhotoAction(s),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: hasPhoto
                          ? const Color(0xFFF1F5F9)
                          : (isPenugasan
                              ? const Color(0xFFD97706)
                              : (isDigantikan ? const Color(0xFF1B3B6F) : AppColors.primary)),
                      foregroundColor: hasPhoto ? const Color(0xFF334155) : Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: hasPhoto ? const BorderSide(color: Color(0xFFCBD5E1)) : BorderSide.none,
                      ),
                    ),
                    icon: Icon(
                      hasPhoto
                          ? Icons.check_rounded
                          : (isPenugasan
                              ? Icons.menu_book_rounded
                              : (isDigantikan ? Icons.people_outline_rounded : Icons.camera_alt_rounded)),
                      size: 15,
                    ),
                    label: Text(
                      hasPhoto ? 'Foto ✓' : (isPenugasan ? 'Tugas' : (isDigantikan ? 'Bukti' : 'Foto')),
                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                // TOMBOL 2: MATERI (TERKUNCI JIKA !hasPhoto)
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _handleOpenJournalModal(s),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: !hasPhoto
                          ? const Color(0xFFF3F4F6)
                          : (hasTopic ? const Color(0xFFECFDF5) : const Color(0xFF059669)),
                      foregroundColor: !hasPhoto
                          ? const Color(0xFF9CA3AF)
                          : (hasTopic ? const Color(0xFF047857) : Colors.white),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: !hasPhoto
                            ? const BorderSide(color: Color(0xFFE5E7EB))
                            : (hasTopic ? const BorderSide(color: Color(0xFFA7F3D0)) : BorderSide.none),
                      ),
                    ),
                    icon: Icon(
                      !hasPhoto ? Icons.lock_outline_rounded : (hasTopic ? Icons.check_rounded : Icons.edit_outlined),
                      size: 15,
                    ),
                    label: Text(
                      hasTopic ? 'Materi ✓' : 'Materi',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                // TOMBOL 3: DAFTAR HADIR (TERKUNCI JIKA !hasPhoto)
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _handleOpenAttendanceModal(s),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: !hasPhoto
                          ? const Color(0xFFF3F4F6)
                          : (hasAttendance ? const Color(0xFFFAF5FF) : const Color(0xFF1B3B6F)),
                      foregroundColor: !hasPhoto
                          ? const Color(0xFF9CA3AF)
                          : (hasAttendance ? const Color(0xFF7E22CE) : Colors.white),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: !hasPhoto
                            ? const BorderSide(color: Color(0xFFE5E7EB))
                            : (hasAttendance ? const BorderSide(color: Color(0xFFD8B4FE)) : BorderSide.none),
                      ),
                    ),
                    icon: Icon(
                      !hasPhoto ? Icons.lock_outline_rounded : (hasAttendance ? Icons.check_rounded : Icons.people_alt_outlined),
                      size: 15,
                    ),
                    label: Text(
                      hasAttendance ? 'Hadir ✓' : 'Hadir',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            )
          else
            // SESI SUDAH LENGKAP: TOMBOL KELOLA (DETAIL, FOTO, EDIT MATERI, EDIT HADIR, HAPUS)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildManageIconButton(
                  icon: Icons.visibility_outlined,
                  label: 'Detail',
                  color: AppColors.primary,
                  onTap: () => _showJournalDetailModal(s),
                ),
                _buildManageIconButton(
                  icon: Icons.camera_alt_outlined,
                  label: 'Foto',
                  color: const Color(0xFF0284C7),
                  onTap: () => _handleOpenPhotoAction(s),
                ),
                _buildManageIconButton(
                  icon: Icons.edit_outlined,
                  label: 'Materi',
                  color: const Color(0xFF059669),
                  onTap: () => _handleOpenJournalModal(s),
                ),
                _buildManageIconButton(
                  icon: Icons.people_alt_outlined,
                  label: 'Hadir',
                  color: const Color(0xFF1B3B6F),
                  onTap: () => _handleOpenAttendanceModal(s),
                ),
                if (j?['id'] != null)
                  _buildManageIconButton(
                    icon: Icons.delete_outline_rounded,
                    label: 'Hapus',
                    color: AppColors.danger,
                    onTap: () => _handleDeleteJournal(_asInt(j!['id'])),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String label,
    required String value,
    required String subtitle,
    required double progress,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textMuted,
                    letterSpacing: 0.3,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(icon, size: 13, color: color),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                  height: 1.1,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  subtitle,
                  textAlign: TextAlign.right,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: const Color(0xFFF1F5F9),
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusTab(String label, String key, Color activeColor) {
    final isSelected = _statusFilter == key;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _statusFilter = key),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: isSelected
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 1))]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
              color: isSelected ? activeColor : AppColors.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget _buildSmallTag(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg)),
    );
  }

  Widget _buildManageIconButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(height: 2),
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildAttendanceMiniCounter(String label, int count, Color fg, Color bg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: fg.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.w600, color: fg)),
            Text('$count', style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: fg)),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailMeta(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
        const SizedBox(height: 2),
        Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
      ],
    );
  }

  Widget _buildDetailBlock(String label, String content, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
          const SizedBox(height: 3),
          Text(
            content,
            style: GoogleFonts.plusJakartaSans(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: AppColors.textPrimary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
