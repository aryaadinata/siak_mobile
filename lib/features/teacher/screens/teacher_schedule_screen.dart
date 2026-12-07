import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/teacher_schedule_notification_service.dart';

class TeacherScheduleScreen extends StatefulWidget {
  const TeacherScheduleScreen({super.key});

  @override
  State<TeacherScheduleScreen> createState() => _TeacherScheduleScreenState();
}

class _TeacherScheduleScreenState extends State<TeacherScheduleScreen> {
  bool _isLoading = true;
  bool _isSyncingReminder = false;
  bool _isFullDay = true; // Mengikuti school_profile.pbm_type ('full_day' = Senin-Jumat, 'non_full_day' = Senin-Sabtu)
  String? _errorMessage;
  List<Map<String, dynamic>> _lessons = [];
  String _selectedDay = 'Semua';
  TeacherReminderState _reminderState = const TeacherReminderState();

  List<String> get _daysFilter => _isFullDay
      ? const ['Semua', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat']
      : const ['Semua', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
  final List<int> _leadMinuteOptions = const [0, 5, 10, 15, 30];

  @override
  void initState() {
    super.initState();
    _loadReminderState();
    _fetchSchedule();
  }

  Future<void> _loadReminderState() async {
    final st = await TeacherScheduleNotificationService.loadState();
    if (mounted) {
      setState(() => _reminderState = st);
    }
  }

  Future<void> _fetchSchedule() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final user = await StorageService.getUser();
      final teacherId = user?['id']?.toString() ?? '';

      if (teacherId.isEmpty) {
        setState(() {
          _errorMessage = 'Sesi guru tidak ditemukan. Harap login kembali.';
          _isLoading = false;
        });
        return;
      }

      // Ambil jadwal guru & pengaturan KBM sekolah (full_day vs non_full_day) secara paralel
      final results = await Future.wait([
        ApiService.get(ApiEndpoints.teacherLessons(teacherId)),
        ApiService.get(ApiEndpoints.schoolProfile).catchError((_) => ApiService.get(ApiEndpoints.systemSettings)),
      ]);
      final res = results[0];
      final profileRes = results[1];

      bool isFullDay = _isFullDay;
      if (profileRes.statusCode == 200) {
        try {
          final pDecoded = jsonDecode(profileRes.body);
          if (pDecoded is Map<String, dynamic> && pDecoded.containsKey('pbm_type')) {
            final pbmType = (pDecoded['pbm_type']?.toString() ?? 'full_day').trim().toLowerCase();
            isFullDay = pbmType != 'non_full_day';
          }
        } catch (_) {}
      }

      if (res.statusCode == 200) {
        final dynamic decoded = jsonDecode(res.body);
        if (decoded is List) {
          final parsed = List<Map<String, dynamic>>.from(decoded);
          if (mounted) {
            setState(() {
              _isFullDay = isFullDay;
              _lessons = parsed;
              if (_isFullDay && _selectedDay.toLowerCase() == 'sabtu') {
                _selectedDay = 'Semua';
              }
            });
          }
          // Sinkronkan alarm pengingat lokal sesuai jadwal & mode KBM sekolah
          final updatedReminder = await TeacherScheduleNotificationService.syncWithLessons(
            parsed,
            isFullDay: isFullDay,
            requestPermissionIfNeeded: false,
          );
          if (mounted) {
            setState(() => _reminderState = updatedReminder);
          }
        }
      } else {
        setState(() {
          _errorMessage = 'Gagal memuat jadwal dari server (Status: ${res.statusCode}).';
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal terhubung ke server backend ($e).';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _toggleReminder(bool nextEnabled) async {
    setState(() => _isSyncingReminder = true);
    try {
      if (nextEnabled) {
        final granted = await TeacherScheduleNotificationService.requestPermission();
        if (!granted && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: AppColors.danger,
              content: Text('Izin notifikasi belum diberikan. Aktifkan izin notifikasi di Pengaturan HP.'),
            ),
          );
          return;
        }
      }
      await TeacherScheduleNotificationService.savePreferences(enabled: nextEnabled);
      final updated = await TeacherScheduleNotificationService.syncWithLessons(
        _lessons,
        isFullDay: _isFullDay,
        requestPermissionIfNeeded: nextEnabled,
      );
      if (!mounted) return;
      setState(() => _reminderState = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: nextEnabled ? AppColors.success : AppColors.textSecondary,
          content: Text(
            nextEnabled
                ? 'Pengingat aktif untuk ${updated.scheduledCount} sesi mengajar mingguan.'
                : 'Pengingat jadwal mengajar dinonaktifkan.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSyncingReminder = false);
    }
  }

  Future<void> _selectLeadMinutes(int minutes) async {
    if (_reminderState.leadMinutes == minutes) return;
    setState(() => _isSyncingReminder = true);
    try {
      await TeacherScheduleNotificationService.savePreferences(leadMinutes: minutes);
      final updated = await TeacherScheduleNotificationService.syncWithLessons(
        _lessons,
        isFullDay: _isFullDay,
        requestPermissionIfNeeded: _reminderState.enabled,
      );
      if (!mounted) return;
      setState(() => _reminderState = updated);
      final label = minutes == 0 ? 'tepat saat jam masuk' : '$minutes menit sebelum mengajar';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.primary,
          duration: const Duration(seconds: 2),
          content: Text('Waktu pengingat diubah: $label (${updated.scheduledCount} sesi).'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSyncingReminder = false);
    }
  }

  Future<void> _handleTestNotification() async {
    final first = _lessons.isNotEmpty ? _lessons.first : null;
    final ok = await TeacherScheduleNotificationService.sendTestNotification(
      sampleSubject: first?['subject_name']?.toString() ?? first?['name']?.toString(),
      sampleClass: first?['class_name']?.toString(),
      sampleTime: first != null ? '${first['start_time'] ?? '08:00'} - ${first['end_time'] ?? '09:30'}' : null,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: ok ? AppColors.success : AppColors.danger,
        content: Text(
          ok
              ? 'Notifikasi uji coba dikirim! Periksa bilah notifikasi HP Anda.'
              : 'Gagal mengirim notifikasi uji coba. Pastikan izin notifikasi aktif & aplikasi sudah di-rebuild penuh.',
        ),
      ),
    );
  }

  Future<void> _handleRequestExactAlarm() async {
    final ok = await TeacherScheduleNotificationService.requestExactAlarmPermission();
    final updated = await TeacherScheduleNotificationService.syncWithLessons(
      _lessons,
      isFullDay: _isFullDay,
    );
    if (!mounted) return;
    setState(() => _reminderState = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: ok ? AppColors.success : AppColors.warning,
        content: Text(
          ok
              ? 'Alarm presisi aktif! Notifikasi jadwal mengajar akan berbunyi tepat waktu.'
              : 'Izin alarm presisi dapat diaktifkan dari menu Pengaturan HP → Alarm & Pengingat.',
        ),
      ),
    );
  }

  List<Map<String, dynamic>> get _visibleLessons {
    return _lessons.where((l) {
      final d = (l['day'] ?? '').toString().trim().toLowerCase();
      if (d == 'minggu') return false;
      if (_isFullDay && d == 'sabtu') return false;
      return true;
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredLessons {
    final base = _visibleLessons;
    if (_selectedDay == 'Semua') return base;
    return base.where((l) => (l['day'] ?? '').toString().trim().toLowerCase() == _selectedDay.toLowerCase()).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(
          'Jadwal Mengajar Riil',
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_active_outlined, color: AppColors.primary),
            onPressed: _handleTestNotification,
            tooltip: 'Tes Notifikasi Jadwal',
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: _fetchSchedule,
            tooltip: 'Segarkan Jadwal',
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildReminderCard() {
    if (kIsWeb) return const SizedBox.shrink();
    final enabled = _reminderState.enabled;
    final leadText = _reminderState.leadMinutes == 0
        ? 'tepat saat jam masuk'
        : '${_reminderState.leadMinutes} menit sebelum masuk';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: enabled ? AppColors.primary.withValues(alpha: 0.35) : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: (enabled ? AppColors.primary : AppColors.textMuted).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  enabled ? Icons.notifications_active_rounded : Icons.notifications_off_outlined,
                  color: enabled ? AppColors.primary : AppColors.textMuted,
                  size: 20,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pengingat Jadwal Mengajar',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      enabled
                          ? 'Aktif • $leadText (${_reminderState.scheduledCount} sesi)'
                          : 'Nonaktif • Aktifkan agar HP mengingatkan sebelum mengajar',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.2,
                        color: enabled ? const Color(0xFF047857) : AppColors.textSecondary,
                        fontWeight: enabled ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isSyncingReminder)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Switch.adaptive(
                  value: enabled,
                  activeTrackColor: AppColors.primary,
                  onChanged: _toggleReminder,
                ),
            ],
          ),
          if (enabled) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Ingatkan:',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _leadMinuteOptions.map((m) {
                        final selected = _reminderState.leadMinutes == m;
                        final lbl = m == 0 ? 'Tepat' : '$m mnt';
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            onTap: _isSyncingReminder ? null : () => _selectLeadMinutes(m),
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: selected ? AppColors.primary : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: selected ? AppColors.primary : AppColors.border,
                                ),
                              ),
                              child: Text(
                                lbl,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: selected ? Colors.white : AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _handleTestNotification,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: BorderSide(color: AppColors.primary.withValues(alpha: 0.45)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.send_rounded, size: 14),
                    label: Text(
                      'Tes Notifikasi',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                if (defaultTargetPlatform == TargetPlatform.android && !_reminderState.exactAlarmGranted) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _handleRequestExactAlarm,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB45309),
                        side: const BorderSide(color: Color(0xFFFCD34D)),
                        backgroundColor: const Color(0xFFFFFBEB),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.alarm_on_rounded, size: 14),
                      label: Text(
                        'Alarm Presisi',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 48),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _fetchSchedule,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                label: const Text('Coba Lagi', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    if (_lessons.isEmpty) {
      return RefreshIndicator(
        onRefresh: _fetchSchedule,
        child: ListView(
          padding: const EdgeInsets.all(32),
          children: [
            const SizedBox(height: 60),
            Icon(Icons.event_busy_rounded, size: 64, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              'Belum Ada Jadwal Mengajar',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              'Tidak ditemukan mata pelajaran aktif yang diampu pada semester ini di sistem SIAKAD.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    final filtered = _filteredLessons;

    return RefreshIndicator(
      onRefresh: _fetchSchedule,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Kartu Pengaturan Pengingat Jadwal Mengajar
          _buildReminderCard(),

          // Filter Hari Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: _daysFilter.map((day) {
                final isSelected = _selectedDay == day;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    selected: isSelected,
                    label: Text(day),
                    labelStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? Colors.white : AppColors.textPrimary,
                    ),
                    selectedColor: AppColors.primary,
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: isSelected ? AppColors.primary : AppColors.border),
                    ),
                    onSelected: (_) => setState(() => _selectedDay = day),
                  ),
                );
              }).toList(),
            ),
          ),

          // Total jadwal & mode KBM banner
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Text(
                  'Menampilkan ${filtered.length} sesi mengajar',
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _isFullDay ? 'Full Day (Sen–Jum)' : '6 Hari (Sen–Sab)',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Daftar Jadwal
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'Tidak ada jadwal untuk hari $_selectedDay',
                      style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (ctx, i) {
                      final item = filtered[i];
                      final day = item['day'] ?? '-';
                      final startTime = item['start_time'] ?? '-';
                      final endTime = item['end_time'] ?? '-';
                      final subject = item['subject_name'] ?? item['name'] ?? 'Mata Pelajaran';
                      final className = item['class_name'] ?? '-';
                      final room = item['room'] ?? '-';
                      final jp = item['credit_hours']?.toString() ?? '-';

                      return _buildScheduleCard(
                        day: day,
                        time: '$startTime - $endTime',
                        kelas: className,
                        mapel: subject,
                        room: room.isNotEmpty && room != '-' ? 'Ruang $room' : 'Kelas $className',
                        jp: '$jp JP',
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleCard({
    required String day,
    required String time,
    required String kelas,
    required String mapel,
    required String room,
    required String jp,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  day,
                  style: GoogleFonts.plusJakartaSans(
                    color: AppColors.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  time,
                  style: GoogleFonts.plusJakartaSans(
                    color: AppColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mapel,
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        kelas,
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.accent),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$room • $jp',
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
