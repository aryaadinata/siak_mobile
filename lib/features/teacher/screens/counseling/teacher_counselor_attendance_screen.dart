import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/storage_service.dart';
import 'counseling_shared_widgets.dart';

class TeacherCounselorAttendanceScreen extends StatefulWidget {
  final int? initialClassId;
  const TeacherCounselorAttendanceScreen({super.key, this.initialClassId});

  @override
  State<TeacherCounselorAttendanceScreen> createState() => _TeacherCounselorAttendanceScreenState();
}

class _TeacherCounselorAttendanceScreenState extends State<TeacherCounselorAttendanceScreen> {
  static const Color _accent = Color(0xFF1B3B6F);

  bool _isLoading = true;
  String? _errorMessage;
  BkAcademicYearInfo _ay = const BkAcademicYearInfo();
  List<Map<String, dynamic>> _classes = [];
  int? _selectedClassId;
  Map<String, dynamic>? _classSummary;
  List<Map<String, dynamic>> _students = [];

  String _statusFilter = 'all'; // 'all', 'attention', 'low', 'perfect'
  String _sortBy = 'name'; // 'name', 'alpa_desc', 'rate_asc', 'rate_desc'
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedClassId = widget.initialClassId;
    _initAndFetch();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndFetch() async {
    _ay = await BkHelper.fetchActiveAcademicYear();
    await _fetchSummary(classId: _selectedClassId);
  }

  Future<void> _fetchSummary({int? classId}) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final user = await StorageService.getUser();
      final teacherId = user?['id']?.toString() ?? '';
      if (teacherId.isEmpty) {
        if (mounted) {
          setState(() {
            _errorMessage = 'Sesi guru tidak ditemukan.';
            _isLoading = false;
          });
        }
        return;
      }

      final res = await ApiService.get(
        ApiEndpoints.counselorAttendanceSummary(
          teacherId,
          academicYearId: _ay.id,
          classId: classId,
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final classesList = (decoded['classes'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          final selClass = decoded['selected_class'] as Map<String, dynamic>?;
          final summary = decoded['class_summary'] as Map<String, dynamic>?;
          final studentsList = (decoded['students'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();

          int? resolvedClassId = classId;
          if (selClass != null && selClass['class_id'] != null) {
            resolvedClassId = BkHelper.asInt(selClass['class_id']);
          } else if (resolvedClassId == null && classesList.isNotEmpty) {
            resolvedClassId = BkHelper.asInt(classesList.first['class_id']);
          }

          if (mounted) {
            setState(() {
              _classes = classesList;
              _selectedClassId = resolvedClassId;
              _classSummary = summary;
              _students = studentsList;
            });
          }
        }
      } else {
        if (mounted) {
          setState(() => _errorMessage = 'Gagal memuat rekap kehadiran (Status: ${res.statusCode}).');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal terhubung ke server ($e).');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> get _processedStudents {
    final q = _searchCtrl.text.trim().toLowerCase();
    final list = _students.where((s) {
      final rate = BkHelper.asDouble(s['attendance_rate']);
      final alpa = BkHelper.asInt(s['alpa']);
      final totalRec = BkHelper.asInt(s['total_recorded']);
      final needsAtt = s['needs_attention'] == true;

      if (_statusFilter == 'attention' && !(needsAtt || alpa > 0)) return false;
      if (_statusFilter == 'low' && !(rate < 85.0)) return false;
      if (_statusFilter == 'perfect' && !(rate == 100.0 && totalRec > 0)) return false;

      if (q.isNotEmpty) {
        final name = (s['name'] ?? '').toString().toLowerCase();
        final nis = (s['nis'] ?? '').toString().toLowerCase();
        final nisn = (s['nisn'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !nis.contains(q) && !nisn.contains(q)) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) {
      if (_sortBy == 'alpa_desc') {
        final cmp = BkHelper.asInt(b['alpa']).compareTo(BkHelper.asInt(a['alpa']));
        if (cmp != 0) return cmp;
        return BkHelper.asDouble(a['attendance_rate']).compareTo(BkHelper.asDouble(b['attendance_rate']));
      }
      if (_sortBy == 'rate_asc') {
        final cmp = BkHelper.asDouble(a['attendance_rate']).compareTo(BkHelper.asDouble(b['attendance_rate']));
        if (cmp != 0) return cmp;
        return BkHelper.asInt(b['alpa']).compareTo(BkHelper.asInt(a['alpa']));
      }
      if (_sortBy == 'rate_desc') {
        return BkHelper.asDouble(b['attendance_rate']).compareTo(BkHelper.asDouble(a['attendance_rate']));
      }
      return (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString());
    });

    return list;
  }

  Color _rateColor(double rate) {
    if (rate >= 90) return AppColors.success;
    if (rate >= 75) return AppColors.warning;
    return AppColors.danger;
  }

  Future<void> _openStudentAttendanceDetail(Map<String, dynamic> student) async {
    final studentId = BkHelper.asInt(student['id']);
    if (studentId <= 0) return;

    showDialog(
      context: context,
      builder: (ctx) {
        bool loading = true;
        Map<String, dynamic>? detailData;
        String recordFilter = 'all'; // 'all', 'A', 'S', 'I', 'D'
        bool started = false;

        return StatefulBuilder(
          builder: (context, setModalState) {
            if (!started) {
              started = true;
              ApiService.get(
                ApiEndpoints.counselorStudentAttendanceDetail(studentId, academicYearId: _ay.id),
              ).then((res) {
                if (res.statusCode == 200) {
                  final decoded = jsonDecode(res.body);
                  if (decoded is Map<String, dynamic>) {
                    detailData = decoded;
                  }
                }
              }).catchError((_) {}).whenComplete(() {
                if (context.mounted) {
                  setModalState(() => loading = false);
                }
              });
            }

            final summary = detailData?['summary'] as Map<String, dynamic>?;
            final allRecords = (detailData?['records'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            final filteredRecords = recordFilter == 'all'
                ? allRecords
                : allRecords.where((r) => (r['status'] ?? '').toString().toUpperCase() == recordFilter).toList();

            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 620, maxWidth: 500),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
                      child: Row(
                        children: [
                          BkStudentAvatar(
                            photo: student['photo']?.toString(),
                            name: student['name']?.toString() ?? 'S',
                            size: 40,
                            accentColor: _accent,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  student['name']?.toString() ?? '-',
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'NIS: ${BkHelper.cleanStr(student['nis'], '-')} • Riwayat Presensi',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: AppColors.border),

                    if (loading)
                      const Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator(),
                      )
                    else ...[
                      // Mini summary
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                        child: Row(
                          children: [
                            _miniCountPill('H', BkHelper.asInt(summary?['hadir'] ?? student['hadir']), AppColors.success),
                            const SizedBox(width: 6),
                            _miniCountPill('S', BkHelper.asInt(summary?['sakit'] ?? student['sakit']), const Color(0xFF1B3B6F)),
                            const SizedBox(width: 6),
                            _miniCountPill('I', BkHelper.asInt(summary?['izin'] ?? student['izin']), AppColors.warning),
                            const SizedBox(width: 6),
                            _miniCountPill('A', BkHelper.asInt(summary?['alpa'] ?? student['alpa']), AppColors.danger),
                            const SizedBox(width: 6),
                            _miniCountPill('D', BkHelper.asInt(summary?['dispensasi'] ?? student['dispensasi']), const Color(0xFF1B3B6F)),
                          ],
                        ),
                      ),

                      // Filter chips
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        child: Row(
                          children: [
                            for (final entry in const [
                              ('all', 'Semua'),
                              ('A', 'Alpa'),
                              ('S', 'Sakit'),
                              ('I', 'Izin'),
                              ('D', 'Dispensasi'),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(entry.$2),
                                  selected: recordFilter == entry.$1,
                                  selectedColor: _accent,
                                  labelStyle: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: recordFilter == entry.$1 ? Colors.white : AppColors.textPrimary,
                                  ),
                                  onSelected: (_) => setModalState(() => recordFilter = entry.$1),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Log list
                      Expanded(
                        child: filteredRecords.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'Belum ada riwayat presensi jurnal yang sesuai filter.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(14),
                                itemCount: filteredRecords.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 8),
                                itemBuilder: (_, i) {
                                  final r = filteredRecords[i];
                                  final stCode = (r['status'] ?? '').toString().toUpperCase();
                                  Color stColor = AppColors.success;
                                  if (stCode == 'A') stColor = AppColors.danger;
                                  if (stCode == 'S') stColor = const Color(0xFF1B3B6F);
                                  if (stCode == 'I') stColor = AppColors.warning;
                                  if (stCode == 'D') stColor = const Color(0xFF1B3B6F);

                                  return Container(
                                    padding: const EdgeInsets.all(11),
                                    decoration: BoxDecoration(
                                      color: AppColors.background,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppColors.border),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                r['subject_name']?.toString() ?? r['lesson_name']?.toString() ?? '-',
                                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
                                              ),
                                            ),
                                            BkBadge(
                                              label: r['status_label']?.toString() ?? stCode,
                                              color: stColor,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${BkHelper.formatDateIndo(r['date']?.toString())} • Pertemuan ${r['meeting_no'] ?? '-'} • ${r['teacher_name'] ?? '-'}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                        if (BkHelper.cleanStr(r['topic']).isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            'Materi: ${r['topic']}',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textPrimary),
                                          ),
                                        ],
                                        if (BkHelper.cleanStr(r['notes']).isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'Catatan: ${r['notes']}',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11,
                                              fontStyle: FontStyle.italic,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = _classSummary;
    final avgRate = BkHelper.asDouble(summary?['average_attendance_rate']);
    final students = _processedStudents;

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
              'Rekap Kehadiran Kelas Binaan',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
            ),
            Text(
              _ay.label,
              style: GoogleFonts.plusJakartaSans(fontSize: 11, color: Colors.white.withValues(alpha: 0.88)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: () => _fetchSummary(classId: _selectedClassId),
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _fetchSummary(classId: _selectedClassId),
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      BkEmptyState(
                        icon: Icons.error_outline_rounded,
                        title: 'Gagal Memuat Rekap Kehadiran',
                        subtitle: _errorMessage!,
                        color: AppColors.danger,
                        actionLabel: 'Coba Lagi',
                        onAction: () => _fetchSummary(classId: _selectedClassId),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_classes.isEmpty)
                        const BkEmptyState(
                          icon: Icons.fact_check_outlined,
                          title: 'Belum Ada Kelas Binaan',
                          subtitle: 'Belum ada rombongan belajar yang ditugaskan kepada Anda pada semester ini.',
                          color: _accent,
                        )
                      else ...[
                        // Selector Kelas Binaan
                        Text(
                          'PILIH KELAS BINAAN',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textSecondary,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: _classes.map((cls) {
                              final cId = BkHelper.asInt(cls['class_id']);
                              final sel = cId == _selectedClassId;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text('Kelas ${cls['class_name'] ?? '-'} (${cls['student_count'] ?? 0})'),
                                  selected: sel,
                                  selectedColor: _accent,
                                  labelStyle: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: sel ? Colors.white : AppColors.textPrimary,
                                  ),
                                  onSelected: (_) {
                                    if (!sel) {
                                      setState(() => _selectedClassId = cId);
                                      _fetchSummary(classId: cId);
                                    }
                                  },
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Ringkasan Kehadiran Rombel
                        if (summary != null) ...[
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
                                      'Rata-Rata Kehadiran Rombel',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    Text(
                                      '${avgRate.toStringAsFixed(1)}%',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: _rateColor(avgRate),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: LinearProgressIndicator(
                                    value: (avgRate / 100).clamp(0.0, 1.0),
                                    minHeight: 7,
                                    backgroundColor: AppColors.background,
                                    valueColor: AlwaysStoppedAnimation<Color>(_rateColor(avgRate)),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    _miniCountPill('Hadir', BkHelper.asInt(summary['total_hadir']), AppColors.success),
                                    const SizedBox(width: 6),
                                    _miniCountPill('Sakit', BkHelper.asInt(summary['total_sakit']), const Color(0xFF1B3B6F)),
                                    const SizedBox(width: 6),
                                    _miniCountPill('Izin', BkHelper.asInt(summary['total_izin']), AppColors.warning),
                                    const SizedBox(width: 6),
                                    _miniCountPill('Alpa', BkHelper.asInt(summary['total_alpa']), AppColors.danger),
                                  ],
                                ),
                                if (BkHelper.asInt(summary['attention_count']) > 0) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: AppColors.danger.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: AppColors.danger.withValues(alpha: 0.25)),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 16),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${summary['attention_count']} siswa membutuhkan perhatian BK (alpa / kehadiran rendah).',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.danger,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Search & Filter Controls
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Cari nama siswa, NIS, atau NISN...',
                            hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                            prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _accent),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final entry in const [
                                ('all', 'Semua'),
                                ('attention', 'Perlu Perhatian'),
                                ('low', 'Hadir < 85%'),
                                ('perfect', '100% Hadir'),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(entry.$2),
                                    selected: _statusFilter == entry.$1,
                                    selectedColor: entry.$1 == 'attention' ? AppColors.danger : _accent,
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: _statusFilter == entry.$1 ? Colors.white : AppColors.textPrimary,
                                    ),
                                    onSelected: (_) => setState(() => _statusFilter = entry.$1),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              '${students.length} siswa ditampilkan',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                            ),
                            const Spacer(),
                            DropdownButton<String>(
                              value: _sortBy,
                              underline: const SizedBox.shrink(),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'name', child: Text('Urut: Nama A-Z')),
                                DropdownMenuItem(value: 'alpa_desc', child: Text('Urut: Alpa Terbanyak')),
                                DropdownMenuItem(value: 'rate_asc', child: Text('Urut: Kehadiran Terendah')),
                                DropdownMenuItem(value: 'rate_desc', child: Text('Urut: Kehadiran Tertinggi')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _sortBy = v);
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        if (students.isEmpty)
                          const BkEmptyState(
                            icon: Icons.check_circle_outline_rounded,
                            title: 'Tidak Ada Data Siswa Sesuai Filter',
                            subtitle: 'Coba ubah filter status kehadiran atau kata kunci pencarian.',
                            color: _accent,
                          )
                        else
                          ...students.map((st) {
                            final rate = BkHelper.asDouble(st['attendance_rate']);
                            final rateClr = _rateColor(rate);
                            final alpa = BkHelper.asInt(st['alpa']);
                            final needsAttention = st['needs_attention'] == true || alpa > 0;
                            final reason = BkHelper.cleanStr(st['attention_reason']);

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                  color: needsAttention
                                      ? AppColors.danger.withValues(alpha: 0.35)
                                      : AppColors.border,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(15),
                                onTap: () => _openStudentAttendanceDetail(st),
                                child: Padding(
                                  padding: const EdgeInsets.all(13),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          BkStudentAvatar(
                                            photo: st['photo']?.toString(),
                                            name: st['name']?.toString() ?? 'S',
                                            size: 40,
                                            accentColor: needsAttention ? AppColors.danger : _accent,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  st['name']?.toString() ?? '-',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 13.5,
                                                    color: AppColors.textPrimary,
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                Text(
                                                  'NIS: ${BkHelper.cleanStr(st['nis'], '-')}',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 11,
                                                    color: AppColors.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                            decoration: BoxDecoration(
                                              color: rateClr.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              '${rate.toStringAsFixed(0)}%',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                                color: rateClr,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          _miniCountPill('H', BkHelper.asInt(st['hadir']), AppColors.success),
                                          const SizedBox(width: 5),
                                          _miniCountPill('S', BkHelper.asInt(st['sakit']), const Color(0xFF1B3B6F)),
                                          const SizedBox(width: 5),
                                          _miniCountPill('I', BkHelper.asInt(st['izin']), AppColors.warning),
                                          const SizedBox(width: 5),
                                          _miniCountPill('A', alpa, AppColors.danger),
                                          const SizedBox(width: 5),
                                          _miniCountPill('D', BkHelper.asInt(st['dispensasi']), const Color(0xFF1B3B6F)),
                                        ],
                                      ),
                                      if (needsAttention) ...[
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            const Icon(Icons.warning_amber_rounded, size: 14, color: AppColors.danger),
                                            const SizedBox(width: 5),
                                            Expanded(
                                              child: Text(
                                                reason.isNotEmpty
                                                    ? reason
                                                    : 'Perlu perhatian BK ($alpa kali alpa)',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.danger,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              'Lihat Detail ›',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: _accent,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                      ],
                    ],
                  ),
      ),
    );
  }

  Widget _miniCountPill(String label, int value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
                color: color,
              ),
            ),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
