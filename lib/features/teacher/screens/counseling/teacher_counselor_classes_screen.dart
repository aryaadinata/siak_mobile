import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/storage_service.dart';
import 'counseling_shared_widgets.dart';
import 'teacher_counselor_attendance_screen.dart';

class TeacherCounselorClassesScreen extends StatefulWidget {
  final int? initialClassId;
  const TeacherCounselorClassesScreen({super.key, this.initialClassId});

  @override
  State<TeacherCounselorClassesScreen> createState() => _TeacherCounselorClassesScreenState();
}

class _TeacherCounselorClassesScreenState extends State<TeacherCounselorClassesScreen> {
  static const Color _accent = Color(0xFF1B3B6F);

  bool _isLoading = true;
  String? _errorMessage;
  BkAcademicYearInfo _ay = const BkAcademicYearInfo();
  List<Map<String, dynamic>> _classes = [];
  List<Map<String, dynamic>> _students = [];

  String _selectedClassId = 'all';
  String _genderFilter = 'all'; // 'all', 'L', 'P'
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.initialClassId != null) {
      _selectedClassId = widget.initialClassId.toString();
    }
    _initAndFetch();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndFetch() async {
    _ay = await BkHelper.fetchActiveAcademicYear();
    await _fetchData();
  }

  Future<void> _fetchData() async {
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
            _errorMessage = 'Sesi guru tidak ditemukan. Silakan login kembali.';
            _isLoading = false;
          });
        }
        return;
      }

      final res = await ApiService.get(
        ApiEndpoints.counselorStudents(teacherId, academicYearId: _ay.id),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final classesList = (decoded['classes'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          final studentsList = (decoded['students'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();

          if (mounted) {
            setState(() {
              _classes = classesList;
              _students = studentsList;
              if (_selectedClassId != 'all' &&
                  !classesList.any((c) => c['class_id']?.toString() == _selectedClassId)) {
                _selectedClassId = 'all';
              }
            });
          }
        }
      } else {
        if (mounted) {
          setState(() => _errorMessage = 'Gagal memuat kelas binaan BK (Status: ${res.statusCode}).');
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

  bool _isMale(Map<String, dynamic> st) {
    final s = (st['sex'] ?? '').toString().trim().toLowerCase();
    return s == 'male' || s == 'laki-laki' || s == 'l';
  }

  bool _isFemale(Map<String, dynamic> st) {
    final s = (st['sex'] ?? '').toString().trim().toLowerCase();
    return s == 'female' || s == 'perempuan' || s == 'p';
  }

  List<Map<String, dynamic>> get _filteredStudents {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _students.where((st) {
      if (_selectedClassId != 'all' && st['class_id']?.toString() != _selectedClassId) {
        return false;
      }
      if (_genderFilter == 'L' && !_isMale(st)) return false;
      if (_genderFilter == 'P' && !_isFemale(st)) return false;
      if (q.isNotEmpty) {
        final name = (st['name'] ?? '').toString().toLowerCase();
        final nis = (st['nis'] ?? '').toString().toLowerCase();
        final nisn = (st['nisn'] ?? '').toString().toLowerCase();
        final cls = (st['class_name'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !nis.contains(q) && !nisn.contains(q) && !cls.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  void _showStudentDetailDialog(Map<String, dynamic> st) {
    final isMale = _isMale(st);
    final classId = BkHelper.asInt(st['class_id']);
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  BkStudentAvatar(
                    photo: st['photo']?.toString(),
                    name: st['name']?.toString() ?? 'Siswa',
                    size: 48,
                    accentColor: _accent,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          st['name']?.toString() ?? '-',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            BkBadge(label: 'Kelas ${st['class_name'] ?? '-'}', color: _accent),
                            BkBadge(
                              label: isMale ? 'Laki-Laki' : 'Perempuan',
                              color: isMale ? const Color(0xFF1B3B6F) : const Color(0xFFDB2777),
                            ),
                            BkBadge(label: BkHelper.cleanStr(st['status'], 'Aktif'), color: AppColors.success),
                          ],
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
              const Divider(height: 20, color: AppColors.border),
              bkDetailRow('NIS', BkHelper.cleanStr(st['nis'], '-')),
              bkDetailRow('NISN', BkHelper.cleanStr(st['nisn'], '-')),
              bkDetailRow('NIK', BkHelper.cleanStr(st['nik'], '-')),
              bkDetailRow('Email', BkHelper.cleanStr(st['email'], '-')),
              bkDetailRow('No. HP Siswa', BkHelper.cleanStr(st['phone'], '-')),
              bkDetailRow('Alamat', BkHelper.cleanStr(st['address'], '-')),
              const Divider(height: 20, color: AppColors.border),
              Text(
                'Informasi Orang Tua / Wali',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              bkDetailRow('Nama Orang Tua', BkHelper.cleanStr(st['parent_name'], '-')),
              bkDetailRow('No. HP Orang Tua', BkHelper.cleanStr(st['parent_phone'], '-')),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TeacherCounselorAttendanceScreen(
                              initialClassId: classId > 0 ? classId : null,
                            ),
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _accent,
                        side: const BorderSide(color: _accent),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.fact_check_outlined, size: 16),
                      label: const Text('Kehadiran', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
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
    final maleCount = _students.where(_isMale).length;
    final femaleCount = _students.where(_isFemale).length;
    final filtered = _filteredStudents;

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
              'Kelas Binaan BK',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16.5, color: Colors.white),
            ),
            Text(
              _ay.label,
              style: GoogleFonts.plusJakartaSans(fontSize: 11, color: Colors.white.withValues(alpha: 0.88)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Rekap Kehadiran',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => TeacherCounselorAttendanceScreen(
                  initialClassId: _selectedClassId != 'all' ? int.tryParse(_selectedClassId) : null,
                ),
              ),
            ),
            icon: const Icon(Icons.fact_check_rounded, color: Colors.white),
          ),
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: _fetchData,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchData,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      BkEmptyState(
                        icon: Icons.error_outline_rounded,
                        title: 'Gagal Memuat Data',
                        subtitle: _errorMessage!,
                        color: AppColors.danger,
                        actionLabel: 'Coba Lagi',
                        onAction: _fetchData,
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Notice Hak Akses Guru BK
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDFA),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFF99F6E4)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: _accent,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: const Icon(Icons.info_outline_rounded, color: Colors.white, size: 17),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Daftar siswa dari rombongan belajar yang resmi ditugaskan kepada Anda sebagai Guru BK pada semester ini.',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  color: const Color(0xFF134E4A),
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 4 KPI Cards (2x2 Grid Ringkas — Sama seperti Siswa Binaan Guru Wali)
                      BkKpiGrid2x2(
                        children: [
                          BkStatCard(
                            label: 'Kelas Binaan',
                            value: '${_classes.length}',
                            unit: 'Rombel',
                            subtitle: 'Semester ini',
                            icon: Icons.layers_rounded,
                            color: _accent,
                          ),
                          BkStatCard(
                            label: 'Total Siswa',
                            value: '${_students.length}',
                            unit: 'Siswa',
                            subtitle: 'Siswa binaan aktif',
                            icon: Icons.groups_rounded,
                            color: const Color(0xFF1B3B6F),
                          ),
                          BkStatCard(
                            label: 'Laki-Laki',
                            value: '$maleCount',
                            unit: 'Siswa',
                            subtitle: _students.isNotEmpty
                                ? '${((maleCount / _students.length) * 100).round()}% dari total'
                                : '-',
                            icon: Icons.male_rounded,
                            color: const Color(0xFF1B3B6F),
                          ),
                          BkStatCard(
                            label: 'Perempuan',
                            value: '$femaleCount',
                            unit: 'Siswi',
                            subtitle: _students.isNotEmpty
                                ? '${((femaleCount / _students.length) * 100).round()}% dari total'
                                : '-',
                            icon: Icons.female_rounded,
                            color: const Color(0xFFDB2777),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      if (_classes.isEmpty)
                        const BkEmptyState(
                          icon: Icons.school_outlined,
                          title: 'Belum Ada Penugasan Kelas Binaan',
                          subtitle:
                              'Anda belum ditugaskan untuk membimbing rombel manapun pada semester ini. Hubungi bagian Akademik/Admin melalui menu Penugasan Guru BK.',
                          color: _accent,
                        )
                      else ...[
                        // Filter Rombel Chips
                        Text(
                          'PILIH ROMBEL KELAS BINAAN',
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
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text('Semua (${_students.length})'),
                                  selected: _selectedClassId == 'all',
                                  selectedColor: _accent,
                                  labelStyle: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: _selectedClassId == 'all' ? Colors.white : AppColors.textPrimary,
                                  ),
                                  onSelected: (_) => setState(() => _selectedClassId = 'all'),
                                ),
                              ),
                              ..._classes.map((cls) {
                                final idStr = cls['class_id']?.toString() ?? '';
                                final sel = _selectedClassId == idStr;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text('${cls['class_name'] ?? '-'} (${cls['student_count'] ?? 0})'),
                                    selected: sel,
                                    selectedColor: _accent,
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: sel ? Colors.white : AppColors.textPrimary,
                                    ),
                                    onSelected: (_) => setState(() => _selectedClassId = idStr),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Search & Gender Filter
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Cari nama siswa, NISN, atau NIS...',
                            hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                            prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _accent),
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
                        Row(
                          children: [
                            _genderChip('Semua', 'all', _accent),
                            const SizedBox(width: 8),
                            _genderChip('Laki-Laki', 'L', const Color(0xFF1B3B6F)),
                            const SizedBox(width: 8),
                            _genderChip('Perempuan', 'P', const Color(0xFFDB2777)),
                            const Spacer(),
                            Text(
                              '${filtered.length} siswa',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        if (filtered.isEmpty)
                          BkEmptyState(
                            icon: Icons.person_search_rounded,
                            title: 'Tidak Ada Siswa yang Sesuai',
                            subtitle: 'Tidak ditemukan siswa sesuai kriteria filter atau kata kunci pencarian.',
                            color: _accent,
                            actionLabel: 'Reset Filter',
                            onAction: () {
                              _searchCtrl.clear();
                              setState(() {
                                _selectedClassId = 'all';
                                _genderFilter = 'all';
                              });
                            },
                          )
                        else
                          ...filtered.map((st) {
                            final isMale = _isMale(st);
                            final parentName = BkHelper.cleanStr(st['parent_name']);
                            final parentPhone = BkHelper.cleanStr(st['parent_phone']);
                            final studentPhone = BkHelper.cleanStr(st['phone']);
                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(15),
                                onTap: () => _showStudentDetailDialog(st),
                                child: Padding(
                                  padding: const EdgeInsets.all(13),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      BkStudentAvatar(
                                        photo: st['photo']?.toString(),
                                        name: st['name']?.toString() ?? 'S',
                                        size: 44,
                                        accentColor: _accent,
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
                                                    st['name']?.toString() ?? '-',
                                                    style: GoogleFonts.plusJakartaSans(
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 13.5,
                                                      color: AppColors.textPrimary,
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                BkBadge(
                                                  label: st['class_name']?.toString() ?? '-',
                                                  color: _accent,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Row(
                                              children: [
                                                Text(
                                                  'NIS: ${BkHelper.cleanStr(st['nis'], '-')} • NISN: ${BkHelper.cleanStr(st['nisn'], '-')}',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 11,
                                                    color: AppColors.textSecondary,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                BkBadge(
                                                  label: isMale ? 'L' : 'P',
                                                  color: isMale ? const Color(0xFF1B3B6F) : const Color(0xFFDB2777),
                                                ),
                                              ],
                                            ),
                                            if (parentName.isNotEmpty || studentPhone.isNotEmpty) ...[
                                              const SizedBox(height: 6),
                                              Wrap(
                                                spacing: 10,
                                                runSpacing: 4,
                                                children: [
                                                  if (studentPhone.isNotEmpty)
                                                    Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        const Icon(Icons.phone_outlined, size: 12, color: AppColors.textMuted),
                                                        const SizedBox(width: 3),
                                                        Text(
                                                          studentPhone,
                                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                                        ),
                                                      ],
                                                    ),
                                                  if (parentName.isNotEmpty)
                                                    Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        const Icon(Icons.family_restroom_rounded, size: 12, color: AppColors.textMuted),
                                                        const SizedBox(width: 3),
                                                        Text(
                                                          parentPhone.isNotEmpty ? '$parentName ($parentPhone)' : parentName,
                                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                                        ),
                                                      ],
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 20),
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

  Widget _genderChip(String label, String value, Color color) {
    final sel = _genderFilter == value;
    return InkWell(
      onTap: () => setState(() => _genderFilter = value),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: sel ? color.withValues(alpha: 0.14) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sel ? color : AppColors.border),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            fontWeight: sel ? FontWeight.bold : FontWeight.w500,
            color: sel ? color : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
