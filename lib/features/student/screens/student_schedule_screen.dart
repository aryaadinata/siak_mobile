import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';

class StudentScheduleScreen extends StatefulWidget {
  const StudentScheduleScreen({super.key});

  @override
  State<StudentScheduleScreen> createState() => _StudentScheduleScreenState();
}

class _StudentScheduleScreenState extends State<StudentScheduleScreen> {
  static const Map<String, Color> _dayColors = {
    'Senin': Color(0xFF1B3B6F),
    'Selasa': Color(0xFF059669),
    'Rabu': Color(0xFF1B3B6F),
    'Kamis': Color(0xFFD97706),
    'Jumat': Color(0xFFE11D48),
    'Sabtu': Color(0xFF0891B2),
  };

  UserModel? _user;
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _data;
  int? _activeYearId;
  String _selectedDay = 'Semua';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initAndFetch();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndFetch() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      _user = UserModel.fromJson(userData);
    }
    try {
      final yrRes = await ApiService.get(ApiEndpoints.activeAcademicYear);
      if (yrRes.statusCode == 200) {
        final yrJson = jsonDecode(yrRes.body);
        if (yrJson is Map<String, dynamic>) {
          _activeYearId = int.tryParse('${yrJson['id'] ?? yrJson['data']?['id'] ?? ''}');
        }
      }
    } catch (_) {}
    await _fetchSchedule();
  }

  Future<void> _fetchSchedule() async {
    if (_user == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentScheduleDetail(_user!.id, academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true) {
          if (mounted) setState(() => _data = decoded);
        } else {
          if (mounted) setState(() => _errorMessage = decoded['error']?.toString() ?? 'Gagal memuat jadwal.');
        }
      } else {
        if (mounted) setState(() => _errorMessage = 'Gagal memuat jadwal (Status: ${res.statusCode}).');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Gagal terhubung ke server ($e).');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String get _todayName {
    const map = ['', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
    return map[DateTime.now().weekday];
  }

  bool _isOngoing(Map<String, dynamic> lesson) {
    if ((lesson['day']?.toString() ?? '') != _todayName) return false;
    int toMin(String? s) {
      if (s == null || s.isEmpty) return -1;
      final parts = s.split(':');
      if (parts.length < 2) return -1;
      return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
    }

    final now = DateTime.now();
    final curr = now.hour * 60 + now.minute;
    final st = toMin(lesson['start_time']?.toString());
    final et = toMin(lesson['end_time']?.toString());
    return st >= 0 && et >= 0 && curr >= st && curr <= et;
  }

  void _showLessonDetail(Map<String, dynamic> lesson) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.menu_book_rounded, color: AppColors.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lesson['subject_name']?.toString() ?? lesson['name']?.toString() ?? 'Mata Pelajaran',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        Text(
                          '${lesson['day'] ?? '-'} • ${lesson['start_time'] ?? '-'} - ${lesson['end_time'] ?? '-'}',
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 20)),
                ],
              ),
              const Divider(height: 20, color: AppColors.border),
              _detailRow('Kode Mapel', lesson['subject_code']?.toString() ?? '-'),
              _detailRow('Beban Jam', '${lesson['credit_hours'] ?? 0} JP'),
              _detailRow('Guru Pengampu', lesson['teacher_name']?.toString() ?? '-'),
              if ((lesson['teacher_nip']?.toString() ?? '').isNotEmpty)
                _detailRow('NIP Guru', lesson['teacher_nip'].toString()),
              _detailRow('Kelas / Ruang', '${lesson['class_name'] ?? '-'} • ${lesson['room'] ?? '-'}'),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary)),
          ),
          const Text(': ', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Expanded(
            child: Text(val, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final school = _data?['school'] as Map<String, dynamic>?;
    final cls = _data?['class'] as Map<String, dynamic>?;
    final summary = _data?['summary'] as Map<String, dynamic>?;
    final ay = _data?['academic_year'] as Map<String, dynamic>?;
    final isFullDay = (school?['pbm_type']?.toString().trim().toLowerCase() ?? 'full_day') != 'non_full_day';
    final days = isFullDay
        ? const ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat']
        : const ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];

    final allLessons = (_data?['lessons'] is List)
        ? (_data!['lessons'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];

    final effectiveSelectedDay = (isFullDay && _selectedDay.toLowerCase() == 'sabtu') ? 'Semua' : _selectedDay;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = allLessons.where((l) {
      final lessonDay = (l['day']?.toString() ?? '').trim();
      if (lessonDay.toLowerCase() == 'minggu') return false;
      if (isFullDay && lessonDay.toLowerCase() == 'sabtu') return false;
      if (effectiveSelectedDay != 'Semua' && lessonDay != effectiveSelectedDay) return false;
      if (q.isNotEmpty) {
        final sub = (l['subject_name']?.toString() ?? '').toLowerCase();
        final teacher = (l['teacher_name']?.toString() ?? '').toLowerCase();
        final room = (l['room']?.toString() ?? '').toLowerCase();
        if (!sub.contains(q) && !teacher.contains(q) && !room.contains(q)) return false;
      }
      return true;
    }).toList();

    final groupedDays = (effectiveSelectedDay == 'Semua' ? days : [effectiveSelectedDay]);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Jadwal Pelajaran',
              style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            Text(
              'Kelas ${cls?['name'] ?? '-'} • ${ay?['label'] ?? 'Tahun Ajaran Aktif'}',
              style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.88), fontSize: 11),
            ),
          ],
        ),
        actions: [
          IconButton(onPressed: _fetchSchedule, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchSchedule,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(_errorMessage!, style: const TextStyle(color: AppColors.danger)),
                      const SizedBox(height: 10),
                      ElevatedButton(onPressed: _fetchSchedule, child: const Text('Coba Lagi')),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // 3 Summary Cards
                      Row(
                        children: [
                          _statBox('Mapel', '${summary?['total_subjects'] ?? 0}', Icons.book_outlined, const Color(0xFF1B3B6F)),
                          const SizedBox(width: 10),
                          _statBox('Sesi / Mgg', '${summary?['total_lessons'] ?? allLessons.length}', Icons.view_week_outlined, const Color(0xFF059669)),
                          const SizedBox(width: 10),
                          _statBox('Total Beban', '${summary?['total_jp'] ?? 0} JP', Icons.timer_outlined, const Color(0xFFD97706)),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Search Bar
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Cari mata pelajaran, guru, atau ruang...',
                          hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                          prefixIcon: const Icon(Icons.search_rounded, size: 20, color: AppColors.primary),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Day Chips
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: ['Semua', ...days].map((d) {
                            final selected = effectiveSelectedDay == d;
                            final isToday = d == _todayName;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(
                                  isToday ? '$d (Hari Ini)' : d,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: selected ? Colors.white : AppColors.textPrimary,
                                  ),
                                ),
                                selected: selected,
                                selectedColor: AppColors.primary,
                                backgroundColor: Colors.white,
                                side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
                                onSelected: (_) => setState(() => _selectedDay = d),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 14),

                      if (filtered.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            children: [
                              const Icon(Icons.event_busy_rounded, size: 38, color: AppColors.textMuted),
                              const SizedBox(height: 10),
                              Text(
                                'Belum Ada Jadwal Ditemukan',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Tidak ada jadwal pelajaran untuk filter hari atau kata kunci yang dipilih.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        )
                      else
                        ...groupedDays.map((day) {
                          final dayLessons = filtered.where((l) => (l['day']?.toString() ?? '') == day).toList();
                          if (dayLessons.isEmpty) return const SizedBox.shrink();
                          final color = _dayColors[day] ?? AppColors.primary;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.08),
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.calendar_today_rounded, size: 15, color: color),
                                          const SizedBox(width: 8),
                                          Text(
                                            day == _todayName ? '$day • Hari Ini' : day,
                                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5, color: color),
                                          ),
                                        ],
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
                                        child: Text(
                                          '${dayLessons.length} Mapel',
                                          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ...dayLessons.map((lesson) {
                                  final ongoing = _isOngoing(lesson);
                                  return InkWell(
                                    onTap: () => _showLessonDetail(lesson),
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: const BoxDecoration(
                                        border: Border(top: BorderSide(color: AppColors.border)),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: ongoing ? AppColors.success.withValues(alpha: 0.14) : color.withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Column(
                                              children: [
                                                Text(
                                                  lesson['start_time']?.toString() ?? '-',
                                                  style: GoogleFonts.jetBrainsMono(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: ongoing ? AppColors.success : color,
                                                  ),
                                                ),
                                                Text(
                                                  lesson['end_time']?.toString() ?? '-',
                                                  style: GoogleFonts.jetBrainsMono(
                                                    fontSize: 10.5,
                                                    color: AppColors.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        lesson['subject_name']?.toString() ?? lesson['name']?.toString() ?? '-',
                                                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                    if (ongoing)
                                                      Container(
                                                        margin: const EdgeInsets.only(left: 6),
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                        decoration: BoxDecoration(
                                                          color: AppColors.success,
                                                          borderRadius: BorderRadius.circular(6),
                                                        ),
                                                        child: const Text(
                                                          'Berlangsung',
                                                          style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  lesson['teacher_name']?.toString() ?? '-',
                                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  'Ruang ${lesson['room'] ?? '-'} • ${lesson['credit_hours'] ?? 0} JP',
                                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 18),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
      ),
    );
  }

  Widget _statBox(String label, String val, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 6),
            Text(val, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
