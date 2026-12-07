import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';

class TeacherGuardianScreen extends StatefulWidget {
  const TeacherGuardianScreen({super.key});

  @override
  State<TeacherGuardianScreen> createState() => _TeacherGuardianScreenState();
}

class _TeacherGuardianScreenState extends State<TeacherGuardianScreen> {
  // Opsi Jenis Bimbingan persis versi Web (TeacherGuardianClient.tsx)
  static const List<Map<String, String>> _guidanceTypeOptions = [
    {'value': 'Akademik', 'label': 'Akademik & Nilai'},
    {'value': 'Karakter & Kedisiplinan', 'label': 'Karakter & Kedisiplinan'},
    {'value': 'Motivasi & Karir', 'label': 'Motivasi & Karir'},
    {'value': 'Pribadi & Sosial', 'label': 'Pribadi & Sosial'},
    {'value': 'Komunikasi Orang Tua', 'label': 'Komunikasi Orang Tua'},
  ];

  // Opsi Kondisi Perkembangan Siswa persis versi Web (TeacherGuardianClient.tsx)
  static const List<Map<String, String>> _conditionOptions = [
    {'value': 'Sangat Baik', 'label': 'Sangat Baik (Konsisten Berprestasi)'},
    {'value': 'Baik', 'label': 'Baik (Normal / Kondusif)'},
    {'value': 'Perlu Perhatian', 'label': 'Perlu Perhatian (Ada Penurunan Nilai/Absen)'},
    {'value': 'Kritis', 'label': 'Kritis (Perlu Tindak Lanjut Segera Bersama Ortu/BK)'},
  ];

  bool _isLoading = true;
  String? _errorMessage;
  String _teacherId = '';
  String _teacherName = 'Guru Wali';
  int? _activeAcademicYearId;

  String _activeTab = 'students'; // 'students' | 'logs'
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _logs = [];
  Map<String, dynamic>? _academicYear;

  // Filter Tab 1: Daftar Siswa Binaan
  final TextEditingController _searchStudentCtrl = TextEditingController();
  String _searchStudent = '';
  String _filterClass = 'all';
  String _filterGender = 'all'; // 'all' | 'L' | 'P'

  // Filter Tab 2: Jurnal Bimbingan
  final TextEditingController _searchLogCtrl = TextEditingController();
  String _searchLog = '';
  String _filterType = 'all';

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  @override
  void dispose() {
    _searchStudentCtrl.dispose();
    _searchLogCtrl.dispose();
    super.dispose();
  }

  int _asInt(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  String _todayIso() {
    final now = DateTime.now();
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${now.year}-${pad(now.month)}-${pad(now.day)}';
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

  Future<void> _initAndLoad() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final user = await StorageService.getUser();
      final tid = user?['id']?.toString() ?? '';
      if (tid.isEmpty) {
        setState(() {
          _errorMessage = 'Sesi guru tidak ditemukan. Silakan login kembali.';
          _isLoading = false;
        });
        return;
      }
      _teacherId = tid;
      _teacherName = (user?['name'] ?? 'Guru Wali').toString();

      // Ambil tahun ajaran aktif agar sinkron dengan versi web
      try {
        final ayRes = await ApiService.get(ApiEndpoints.activeAcademicYear);
        if (ayRes.statusCode == 200) {
          final ayData = jsonDecode(ayRes.body);
          if (ayData is Map<String, dynamic> && ayData['id'] != null) {
            _activeAcademicYearId = _asInt(ayData['id']);
          }
        }
      } catch (_) {}

      await _loadGuardianData();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Gagal memuat data Guru Wali ($e).';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadGuardianData() async {
    if (_teacherId.isEmpty) return;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final responses = await Future.wait([
        ApiService.get(ApiEndpoints.teacherGuardianStudents(_teacherId, academicYearId: _activeAcademicYearId)),
        ApiService.get(ApiEndpoints.teacherGuardianLogs(_teacherId, academicYearId: _activeAcademicYearId)),
      ]);

      if (responses[0].statusCode == 200) {
        final sData = jsonDecode(responses[0].body);
        if (sData is Map<String, dynamic> && sData['success'] == true) {
          _students = ((sData['students'] as List<dynamic>?) ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          if (sData['academic_year'] is Map<String, dynamic>) {
            _academicYear = sData['academic_year'] as Map<String, dynamic>;
          }
        }
      } else {
        _errorMessage = 'Gagal memuat daftar siswa binaan (Status: ${responses[0].statusCode}).';
      }

      if (responses[1].statusCode == 200) {
        final lData = jsonDecode(responses[1].body);
        if (lData is Map<String, dynamic> && lData['success'] == true) {
          _logs = ((lData['logs'] as List<dynamic>?) ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
        }
      }
    } catch (e) {
      _errorMessage = 'Gagal terhubung ke server ($e).';
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // Daftar kelas rombel unik dari siswa binaan
  List<Map<String, dynamic>> get _availableClasses {
    final map = <String, int>{};
    for (final s in _students) {
      final cls = _studentClassName(s);
      map[cls] = (map[cls] ?? 0) + 1;
    }
    final list = map.entries
        .map((e) => {'name': e.key, 'count': e.value})
        .toList();
    list.sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    return list;
  }

  String _studentClassName(Map<String, dynamic> s) {
    final c = (s['class_name'] ?? '').toString().trim();
    if (c.isNotEmpty) return c;
    final g = s['grade'];
    if (g != null && g.toString().isNotEmpty) return 'Kelas $g';
    return 'Lainnya';
  }

  bool _isMale(dynamic sexVal) {
    final sex = (sexVal ?? '').toString().toLowerCase().trim();
    return sex == 'male' || sex == 'l' || sex == 'laki-laki' || sex == 'm';
  }

  bool _isFemale(dynamic sexVal) {
    final sex = (sexVal ?? '').toString().toLowerCase().trim();
    return sex == 'female' || sex == 'p' || sex == 'perempuan' || sex == 'f';
  }

  // Statistik KPI Ringkas (4 metrik persis Web)
  int get _parentsConnected => _students.where((s) {
        final pp = (s['parent_phone'] ?? '').toString().trim();
        final sp = (s['phone'] ?? '').toString().trim();
        return pp.isNotEmpty || sp.isNotEmpty;
      }).length;

  int get _avgAttendanceRate {
    int totalPresent = 0;
    int totalAbsent = 0;
    for (final s in _students) {
      totalPresent += _asInt(s['attendance_present_count']);
      totalAbsent += _asInt(s['attendance_absent_count']);
    }
    final total = totalPresent + totalAbsent;
    return total > 0 ? ((totalPresent / total) * 100).round() : 100;
  }

  // Filter Tab 1: Daftar Siswa Binaan
  List<Map<String, dynamic>> get _filteredStudents {
    return _students.where((s) {
      if (_filterClass != 'all' && _studentClassName(s) != _filterClass) {
        return false;
      }
      if (_filterGender == 'L' && !_isMale(s['sex'])) return false;
      if (_filterGender == 'P' && !_isFemale(s['sex'])) return false;
      if (_searchStudent.trim().isNotEmpty) {
        final q = _searchStudent.toLowerCase().trim();
        final name = (s['student_name'] ?? s['name'] ?? '').toString().toLowerCase();
        final nis = (s['nis'] ?? '').toString().toLowerCase();
        final nisn = (s['nisn'] ?? '').toString().toLowerCase();
        final cls = (s['class_name'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !nis.contains(q) && !nisn.contains(q) && !cls.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  // Filter Tab 2: Jurnal Bimbingan
  List<Map<String, dynamic>> get _filteredLogs {
    return _logs.where((l) {
      if (_filterType != 'all' && (l['guidance_type'] ?? '').toString() != _filterType) {
        return false;
      }
      if (_searchLog.trim().isNotEmpty) {
        final q = _searchLog.toLowerCase().trim();
        final name = (l['student_name'] ?? '').toString().toLowerCase();
        final topic = (l['topic'] ?? '').toString().toLowerCase();
        final prob = (l['problem_description'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !topic.contains(q) && !prob.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  // ===========================================================================
  // MODAL 1: CATAT SESI BIMBINGAN SISWA (INDIVIDU & KELOMPOK — PERSIS WEB)
  // ===========================================================================
  Future<void> _openNewLogModal({int? presetStudentId}) async {
    if (_students.isEmpty) {
      _showSnack('Belum ada siswa binaan yang ditugaskan kepada Anda.', isError: true);
      return;
    }

    String targetMode = 'individual'; // 'individual' | 'group'
    int? selectedStudentId = presetStudentId ?? _asInt(_students.first['student_id']);
    List<int> selectedGroupIds = presetStudentId != null
        ? [presetStudentId]
        : _students.map((s) => _asInt(s['student_id'])).toList();

    String logDate = _todayIso();
    String guidanceType = 'Akademik';
    String studentCondition = 'Baik';
    bool isSubmitting = false;

    final topicCtrl = TextEditingController();
    final problemCtrl = TextEditingController();
    final solutionCtrl = TextEditingController();

    final resultMsg = await showDialog<String>(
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
                  maxHeight: MediaQuery.of(ctx).size.height * 0.88,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header Modal (Persis Web)
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(bottom: BorderSide(color: AppColors.border)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: const Color(0xFFBFDBFE)),
                            ),
                            child: const Icon(Icons.menu_book_rounded, color: AppColors.primary, size: 19),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Catat Sesi Bimbingan Siswa',
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
                                ),
                                Text(
                                  'Rekam hasil pendampingan, konseling, atau pemantauan siswa binaan.',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),

                    // Form Body
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. Tipe Sesi Bimbingan: Individu vs Kelompok
                            Text('Tipe Sesi Bimbingan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      onTap: () => setModalState(() => targetMode = 'individual'),
                                      borderRadius: BorderRadius.circular(9),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 9),
                                        decoration: BoxDecoration(
                                          color: targetMode == 'individual' ? Colors.white : Colors.transparent,
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.person_rounded,
                                              size: 15,
                                              color: targetMode == 'individual' ? AppColors.primary : AppColors.textSecondary,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              'Individu (1 Siswa)',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: targetMode == 'individual' ? AppColors.primary : AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: InkWell(
                                      onTap: () {
                                        setModalState(() {
                                          targetMode = 'group';
                                          if (selectedGroupIds.isEmpty) {
                                            selectedGroupIds = _students.map((s) => _asInt(s['student_id'])).toList();
                                          }
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(9),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 9),
                                        decoration: BoxDecoration(
                                          color: targetMode == 'group' ? Colors.white : Colors.transparent,
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.groups_rounded,
                                              size: 16,
                                              color: targetMode == 'group' ? const Color(0xFF1B3B6F) : AppColors.textSecondary,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              'Kelompok (${_students.length})',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: targetMode == 'group' ? const Color(0xFF1B3B6F) : AppColors.textSecondary,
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
                            const SizedBox(height: 14),

                            // 2. Pemilih Siswa Berdasarkan Mode
                            if (targetMode == 'individual') ...[
                              Text('Pilih Siswa Binaan *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              DropdownButtonFormField<int>(
                                initialValue: selectedStudentId,
                                isExpanded: true,
                                hint: const Text('-- Pilih Siswa Binaan --', style: TextStyle(fontSize: 12.5)),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                items: _students.map((s) {
                                  final sid = _asInt(s['student_id']);
                                  final name = (s['student_name'] ?? s['name'] ?? 'Siswa').toString();
                                  final cls = _studentClassName(s);
                                  final nis = (s['nis'] ?? '-').toString();
                                  return DropdownMenuItem<int>(
                                    value: sid,
                                    child: Text(
                                      '$name ($cls) • NIS: $nis',
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                }).toList(),
                                onChanged: (val) => setModalState(() => selectedStudentId = val),
                              ),
                            ] else ...[
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Pilih Siswa Bimbingan *',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => setModalState(() {
                                      selectedGroupIds = _students.map((s) => _asInt(s['student_id'])).toList();
                                    }),
                                    child: Text(
                                      'Pilih Semua (${_students.length})',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary),
                                    ),
                                  ),
                                  const Text(' • ', style: TextStyle(color: AppColors.textMuted)),
                                  InkWell(
                                    onTap: () => setModalState(() => selectedGroupIds = []),
                                    child: Text(
                                      'Kosongkan',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Container(
                                constraints: const BoxConstraints(maxHeight: 185),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF3F5F9),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  padding: const EdgeInsets.all(4),
                                  itemCount: _students.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (_, idx) {
                                    final s = _students[idx];
                                    final sid = _asInt(s['student_id']);
                                    final name = (s['student_name'] ?? s['name'] ?? 'Siswa').toString();
                                    final cls = _studentClassName(s);
                                    final nis = (s['nis'] ?? '-').toString();
                                    final photoUrl = ApiEndpoints.resolveMediaUrl(s['photo']?.toString());
                                    final isChecked = selectedGroupIds.contains(sid);

                                    return InkWell(
                                      onTap: () {
                                        setModalState(() {
                                          if (isChecked) {
                                            selectedGroupIds.remove(sid);
                                          } else {
                                            selectedGroupIds.add(sid);
                                          }
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: isChecked ? const Color(0xFFEFF6FF) : Colors.transparent,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: Checkbox(
                                                value: isChecked,
                                                activeColor: AppColors.primary,
                                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                onChanged: (v) {
                                                  setModalState(() {
                                                    if (v == true) {
                                                      if (!selectedGroupIds.contains(sid)) selectedGroupIds.add(sid);
                                                    } else {
                                                      selectedGroupIds.remove(sid);
                                                    }
                                                  });
                                                },
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            CircleAvatar(
                                              radius: 13,
                                              backgroundColor: const Color(0xFFDBEAFE),
                                              backgroundImage: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image'))
                                                  ? NetworkImage(photoUrl)
                                                  : null,
                                              child: (photoUrl.isEmpty || photoUrl.startsWith('data:image'))
                                                  ? Text(
                                                      name.isNotEmpty ? name[0].toUpperCase() : 'S',
                                                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primary),
                                                    )
                                                  : null,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    name,
                                                    style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                  Text(
                                                    '$cls • NIS: $nis',
                                                    style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppColors.textMuted),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: isChecked ? AppColors.primary : const Color(0xFFE2E8F0),
                                                borderRadius: BorderRadius.circular(20),
                                              ),
                                              child: Text(
                                                isChecked ? 'Terpilih' : 'Lewati',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: isChecked ? Colors.white : AppColors.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Terpilih: ${selectedGroupIds.length} dari ${_students.length} siswa binaan. Riwayat sesi akan tercatat ke jurnal masing-masing siswa.',
                                style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textSecondary),
                              ),
                            ],
                            const SizedBox(height: 12),

                            // 3. Tanggal Sesi + Jenis Bimbingan (2 kolom persis Web)
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Tanggal Sesi *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 6),
                                      InkWell(
                                        onTap: () async {
                                          final init = DateTime.tryParse(logDate) ?? DateTime.now();
                                          final picked = await showDatePicker(
                                            context: ctx,
                                            initialDate: init,
                                            firstDate: DateTime(2020),
                                            lastDate: DateTime(2035),
                                          );
                                          if (picked != null) {
                                            String pad(int n) => n.toString().padLeft(2, '0');
                                            setModalState(() {
                                              logDate = '${picked.year}-${pad(picked.month)}-${pad(picked.day)}';
                                            });
                                          }
                                        },
                                        child: InputDecorator(
                                          decoration: InputDecoration(
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                            suffixIcon: const Icon(Icons.calendar_today_rounded, size: 15),
                                          ),
                                          child: Text(logDate, style: const TextStyle(fontSize: 12)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Jenis Bimbingan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 6),
                                      DropdownButtonFormField<String>(
                                        initialValue: guidanceType,
                                        isExpanded: true,
                                        decoration: InputDecoration(
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                        items: _guidanceTypeOptions
                                            .map((opt) => DropdownMenuItem<String>(
                                                  value: opt['value'],
                                                  child: Text(
                                                    opt['label']!,
                                                    style: const TextStyle(fontSize: 12),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ))
                                            .toList(),
                                        onChanged: (v) {
                                          if (v != null) setModalState(() => guidanceType = v);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // 4. Topik / Pokok Pembahasan
                            Text('Topik / Pokok Pembahasan *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            TextField(
                              controller: topicCtrl,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Misal: Evaluasi hasil ulangan tengah semester & kehadiran',
                                hintStyle: const TextStyle(fontSize: 11.5),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              ),
                            ),
                            const SizedBox(height: 12),

                            // 5. Catatan Masalah / Pembahasan
                            Text('Catatan Masalah / Pembahasan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            TextField(
                              controller: problemCtrl,
                              maxLines: 2,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Uraikan kendala belajar, catatan sikap, atau hal yang dikonsultasikan...',
                                hintStyle: const TextStyle(fontSize: 11.5),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              ),
                            ),
                            const SizedBox(height: 12),

                            // 6. Rencana Tindak Lanjut / Solusi
                            Text('Rencana Tindak Lanjut / Solusi', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            TextField(
                              controller: solutionCtrl,
                              maxLines: 2,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Langkah perbaikan yang disepakati bersama siswa...',
                                hintStyle: const TextStyle(fontSize: 11.5),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              ),
                            ),
                            const SizedBox(height: 12),

                            // 7. Kondisi Perkembangan Siswa
                            Text('Kondisi Perkembangan Siswa', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              initialValue: studentCondition,
                              isExpanded: true,
                              decoration: InputDecoration(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              items: _conditionOptions
                                  .map((opt) => DropdownMenuItem<String>(
                                        value: opt['value'],
                                        child: Text(
                                          opt['label']!,
                                          style: const TextStyle(fontSize: 12),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setModalState(() => studentCondition = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Footer Modal
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF9FAFB),
                        border: Border(top: BorderSide(color: AppColors.border)),
                      ),
                      child: Row(
                        children: [
                          OutlinedButton(
                            onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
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
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                      List<int> targetIds = [];
                                      if (targetMode == 'individual') {
                                        if (selectedStudentId == null) {
                                          _showSnack('Pilih siswa binaan terlebih dahulu.', isError: true);
                                          return;
                                        }
                                        targetIds = [selectedStudentId!];
                                      } else {
                                        if (selectedGroupIds.isEmpty) {
                                          _showSnack('Centang minimal 1 siswa binaan yang mengikuti sesi kelompok.', isError: true);
                                          return;
                                        }
                                        targetIds = List<int>.from(selectedGroupIds);
                                      }

                                      if (topicCtrl.text.trim().isEmpty) {
                                        _showSnack('Masukkan topik / pokok pembahasan bimbingan.', isError: true);
                                        return;
                                      }

                                      setModalState(() => isSubmitting = true);
                                      try {
                                        final payload = {
                                          'student_ids': targetIds,
                                          'teacher_id': int.tryParse(_teacherId) ?? _teacherId,
                                          'date': logDate,
                                          'guidance_type': guidanceType,
                                          'topic': topicCtrl.text.trim(),
                                          'problem_description': problemCtrl.text.trim(),
                                          'follow_up_solution': solutionCtrl.text.trim(),
                                          'student_condition': studentCondition,
                                          'is_parent_notified': false,
                                        };
                                        final res = await ApiService.post(ApiEndpoints.teacherGuardianLogsSubmit, payload);
                                        if (!ctx.mounted) return;
                                        final data = jsonDecode(res.body);
                                        if (res.statusCode == 200 && data['success'] == true) {
                                          Navigator.pop(
                                            ctx,
                                            data['message']?.toString() ??
                                                'Catatan bimbingan untuk ${targetIds.length} siswa berhasil disimpan.',
                                          );
                                        } else {
                                          _showSnack(
                                            data['error']?.toString() ?? data['detail']?.toString() ?? 'Gagal menyimpan catatan.',
                                            isError: true,
                                          );
                                          setModalState(() => isSubmitting = false);
                                        }
                                      } catch (e) {
                                        if (!ctx.mounted) return;
                                        _showSnack('Gagal menghubungi server: $e', isError: true);
                                        setModalState(() => isSubmitting = false);
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: isSubmitting
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.check_rounded, size: 17),
                              label: Text(
                                isSubmitting ? 'Menyimpan...' : 'Simpan Catatan',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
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

    topicCtrl.dispose();
    problemCtrl.dispose();
    solutionCtrl.dispose();

    if (resultMsg != null) {
      await _loadGuardianData();
      _showSnack(resultMsg);
    }
  }

  // ===========================================================================
  // MODAL 2: RIWAYAT BIMBINGAN SATU SISWA (PERSIS WEB)
  // ===========================================================================
  void _showStudentHistoryModal(Map<String, dynamic> student) {
    final sid = _asInt(student['student_id']);
    final sName = (student['student_name'] ?? student['name'] ?? 'Siswa').toString();
    final cls = _studentClassName(student);
    final studentLogs = _logs.where((l) => _asInt(l['student_id']) == sid).toList();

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
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Riwayat Bimbingan: $sName',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$cls • Total: ${studentLogs.length} sesi tercatat',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),

              // Body
              Flexible(
                child: studentLogs.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          'Belum ada sesi bimbingan yang tercatat untuk siswa ini.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        shrinkWrap: true,
                        itemCount: studentLogs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final log = studentLogs[idx];
                          final cond = (log['student_condition'] ?? 'Baik').toString();
                          final prob = (log['problem_description'] ?? '').toString().trim();
                          final sol = (log['follow_up_solution'] ?? '').toString().trim();
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F5F9),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEFF6FF),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFFBFDBFE)),
                                        ),
                                        child: Text(
                                          (log['guidance_type'] ?? 'Akademik').toString(),
                                          style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      (log['date'] ?? '-').toString(),
                                      style: GoogleFonts.jetBrainsMono(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  (log['topic'] ?? '-').toString(),
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                                ),
                                if (prob.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: const Color(0xFFE2E8F0)),
                                    ),
                                    child: Text(prob, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
                                  ),
                                ],
                                if (sol.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Solusi/Tindak Lanjut: $sol',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textPrimary),
                                  ),
                                ],
                                const SizedBox(height: 6),
                                _buildConditionBadge(cond),
                              ],
                            ),
                          );
                        },
                      ),
              ),

              // Footer
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: const BoxDecoration(
                  color: Color(0xFFF9FAFB),
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openNewLogModal(presetStudentId: sid);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Catat Bimbingan Baru', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                    OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Text('Tutup', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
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

  // ===========================================================================
  // MODAL 3: HAPUS CATATAN BIMBINGAN (DELETE /api/guardian/guidance-logs/{id})
  // ===========================================================================
  Future<void> _handleDeleteLog(int logId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Hapus Catatan?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: const Text('Apakah Anda yakin ingin menghapus catatan bimbingan ini?'),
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
      final res = await ApiService.delete(ApiEndpoints.teacherGuardianLogDelete(logId));
      final data = jsonDecode(res.body);
      if (res.statusCode == 200 && data['success'] == true) {
        await _loadGuardianData();
        _showSnack('Catatan bimbingan berhasil dihapus.');
      } else {
        _showSnack(data['error']?.toString() ?? 'Gagal menghapus catatan.', isError: true);
      }
    } catch (e) {
      _showSnack('Gagal menghubungi server: $e', isError: true);
    }
  }

  // ===========================================================================
  // MODAL 4: KONTAK & PRATINJAU PESAN WA ORANG TUA (FORMAT PERSIS WEB)
  // ===========================================================================
  void _showWhatsAppPreviewModal({
    required String title,
    required String phone,
    required String message,
  }) {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final waNumber = cleanPhone.startsWith('0') ? '62${cleanPhone.substring(1)}' : cleanPhone;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 480,
            maxHeight: MediaQuery.of(ctx).size.height * 0.80,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                color: const Color(0xFF047857),
                child: Row(
                  children: [
                    const Icon(Icons.chat_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5)),
                          Text('Nomor WA: +$waNumber', style: GoogleFonts.plusJakartaSans(color: Colors.white70, fontSize: 11)),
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
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: SelectableText(
                      message,
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: const Color(0xFF064E3B), height: 1.45),
                    ),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: const BoxDecoration(
                  color: Color(0xFFF9FAFB),
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: phone));
                          Navigator.pop(ctx);
                          _showSnack('Nomor telepon disalin: $phone');
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF047857),
                          side: const BorderSide(color: Color(0xFF6EE7B7)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.phone_outlined, size: 15),
                        label: const Text('Salin Nomor', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: message));
                          Navigator.pop(ctx);
                          _showSnack('Pesan WA berhasil disalin ke clipboard!');
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('Salin Pesan WA', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                      ),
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

  void _handleContactParentStudent(Map<String, dynamic> s) {
    final phone = ((s['parent_phone'] ?? '').toString().trim().isNotEmpty
            ? s['parent_phone']
            : s['phone'])
        ?.toString()
        .trim() ??
        '';
    if (phone.isEmpty) {
      _showSnack('Nomor telepon orang tua / siswa belum terdaftar di sistem.', isError: true);
      return;
    }
    final name = (s['student_name'] ?? 'Siswa').toString();
    final cls = _studentClassName(s);
    final msg =
        'Yth. Bapak/Ibu Wali dari Ananda $name ($cls),\n\n'
        'Saya $_teacherName selaku Guru Wali Ananda di sekolah, ingin menyampaikan pemantauan berkala dan menyapa Bapak/Ibu.\n\n'
        'Terima kasih atas perhatian dan kerjasamanya.';
    _showWhatsAppPreviewModal(title: 'Hubungi Orang Tua / Wali', phone: phone, message: msg);
  }

  void _handleShareLogToParent(Map<String, dynamic> log) {
    final phone = (log['parent_phone'] ?? '').toString().trim();
    if (phone.isEmpty) {
      _showSnack('Nomor telepon orang tua belum terdaftar di sistem.', isError: true);
      return;
    }
    final sName = (log['student_name'] ?? 'Siswa').toString();
    final tName = (log['teacher_name'] ?? _teacherName).toString();
    final sol = (log['follow_up_solution'] ?? '').toString().trim();
    final msg =
        'Yth. Bapak/Ibu Wali dari $sName,\n\n'
        'Berikut ringkasan hasil sesi bimbingan berkala bersama Guru Wali:\n'
        '- Tanggal: ${log['date'] ?? '-'}\n'
        '- Topik: ${log['topic'] ?? '-'} (${log['guidance_type'] ?? 'Akademik'})\n'
        '- Hasil/Rencana Tindak Lanjut: ${sol.isNotEmpty ? sol : '-'}\n'
        '- Kondisi Perkembangan: ${log['student_condition'] ?? 'Baik'}\n\n'
        'Salam hormat,\n$tName';
    _showWhatsAppPreviewModal(title: 'Kirim Ringkasan Bimbingan', phone: phone, message: msg);
  }

  @override
  Widget build(BuildContext context) {
    final ayLabel = _academicYear != null
        ? 'T.A. ${_academicYear!['year']} (${_academicYear!['semester']})'
        : 'Tahun Ajaran Aktif';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Siswa Binaan (Guru Wali)',
              style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            Text(
              ayLabel,
              style: GoogleFonts.plusJakartaSans(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              onPressed: _students.isEmpty ? null : () => _openNewLogModal(),
              style: TextButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey.shade300,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: Text('Bimbingan', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: _loadGuardianData,
            tooltip: 'Muat Ulang Data',
          ),
        ],
      ),
      body: _buildBody(),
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
              Text(_errorMessage!, textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary, fontSize: 13)),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _initAndLoad,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                label: const Text('Coba Lagi', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadGuardianData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          // 1. 4 Kartu Statistik Metrik Ringkas (2x2 Grid Compact — Persis Web)
          Row(
            children: [
              Expanded(
                child: _buildKpiCard(
                  title: 'SISWA BINAAN',
                  value: '${_students.length}',
                  unit: 'Siswa',
                  subtitle: 'Total siswa binaan aktif',
                  icon: Icons.groups_rounded,
                  color: AppColors.primary,
                  bgColor: const Color(0xFFEFF6FF),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildKpiCard(
                  title: 'SESI BIMBINGAN',
                  value: '${_logs.length}',
                  unit: 'Jurnal',
                  subtitle: 'Catatan pembinaan siswa',
                  icon: Icons.menu_book_rounded,
                  color: const Color(0xFF1B3B6F),
                  bgColor: const Color(0xFFFAF5FF),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildKpiCard(
                  title: 'KONTAK ORTU',
                  value: '$_parentsConnected',
                  unit: '/ ${_students.length} WA',
                  subtitle: 'Terhubung WhatsApp',
                  icon: Icons.chat_bubble_outline_rounded,
                  color: const Color(0xFF059669),
                  bgColor: const Color(0xFFECFDF5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildKpiCard(
                  title: 'RATA-RATA PRESENSI',
                  value: '$_avgAttendanceRate%',
                  unit: 'Hadir',
                  subtitle: 'Kehadiran kumulatif',
                  icon: Icons.check_circle_outline_rounded,
                  color: const Color(0xFFD97706),
                  bgColor: const Color(0xFFFFFBEB),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 2. Tab Switcher (Persis Web)
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _activeTab = 'students'),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _activeTab == 'students' ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.people_outline_rounded,
                            size: 16,
                            color: _activeTab == 'students' ? AppColors.primary : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Siswa Binaan (${_students.length})',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: _activeTab == 'students' ? AppColors.primary : AppColors.textSecondary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _activeTab = 'logs'),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _activeTab == 'logs' ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.book_outlined,
                            size: 16,
                            color: _activeTab == 'logs' ? AppColors.primary : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Jurnal Bimbingan (${_logs.length})',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: _activeTab == 'logs' ? AppColors.primary : AppColors.textSecondary,
                              ),
                              overflow: TextOverflow.ellipsis,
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
          const SizedBox(height: 14),

          // 3. Konten Tab Aktif
          if (_activeTab == 'students') _buildStudentsSection() else _buildLogsSection(),
        ],
      ),
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String unit,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.textSecondary, letterSpacing: 0.4),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: bgColor, borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, size: 15, color: color),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  unit,
                  style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppColors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: DAFTAR SISWA BINAAN (PERSIS WEB)
  // ===========================================================================
  Widget _buildStudentsSection() {
    final filtered = _filteredStudents;
    final classes = _availableClasses;
    final hasActiveFilter = _searchStudent.trim().isNotEmpty || _filterClass != 'all' || _filterGender != 'all';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Toolbar Pencarian & Filter
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _searchStudentCtrl,
                onChanged: (val) => setState(() => _searchStudent = val),
                style: GoogleFonts.plusJakartaSans(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Cari nama siswa, NISN, atau kelas...',
                  hintStyle: const TextStyle(fontSize: 12),
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  suffixIcon: _searchStudent.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchStudentCtrl.clear();
                            setState(() => _searchStudent = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFFF3F5F9),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                ),
              ),
              const SizedBox(height: 10),

              // Filter Kelas Rombel + Gender
              Row(
                children: [
                  if (classes.isNotEmpty) ...[
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(_filterClass),
                        initialValue: _filterClass == 'all' || classes.any((c) => c['name'] == _filterClass) ? _filterClass : 'all',
                        isExpanded: true,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: const Color(0xFFF3F5F9),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 'all',
                            child: Text('Semua Rombel (${_students.length})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                          ),
                          ...classes.map((cls) => DropdownMenuItem<String>(
                                value: cls['name'] as String,
                                child: Text('${cls['name']} (${cls['count']})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                              )),
                        ],
                        onChanged: (v) => setState(() => _filterClass = v ?? 'all'),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  _buildGenderPill('Semua', 'all'),
                  const SizedBox(width: 4),
                  _buildGenderPill('L', 'L'),
                  const SizedBox(width: 4),
                  _buildGenderPill('P', 'P'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (filtered.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                const Icon(Icons.groups_outlined, size: 46, color: AppColors.primary),
                const SizedBox(height: 10),
                Text(
                  hasActiveFilter ? 'Siswa Tidak Ditemukan' : 'Belum Ada Siswa Binaan',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
                const SizedBox(height: 4),
                Text(
                  hasActiveFilter
                      ? 'Tidak ada data siswa yang cocok dengan filter atau kata kunci pencarian Anda.'
                      : 'Akun Anda belum memiliki penugasan siswa binaan pada Tahun Ajaran aktif ini. Siswa binaan akan ditetapkan oleh Administrator / Waka Kesiswaan.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                ),
                if (hasActiveFilter) ...[
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () {
                      _searchStudentCtrl.clear();
                      setState(() {
                        _searchStudent = '';
                        _filterClass = 'all';
                        _filterGender = 'all';
                      });
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: Color(0xFFBFDBFE)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Reset Filter', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
          )
        else
          ...filtered.map(_buildStudentCard),
      ],
    );
  }

  Widget _buildGenderPill(String label, String key) {
    final sel = _filterGender == key;
    final activeBg = key == 'L'
        ? const Color(0xFFDBEAFE)
        : (key == 'P' ? const Color(0xFFFCE7F3) : const Color(0xFFE2E8F0));
    final activeFg = key == 'L'
        ? const Color(0xFF1B3B6F)
        : (key == 'P' ? const Color(0xFFBE185D) : AppColors.textPrimary);

    return InkWell(
      onTap: () => setState(() => _filterGender = key),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: sel ? activeBg : const Color(0xFFF3F5F9),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: sel ? activeFg.withValues(alpha: 0.4) : AppColors.border),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: sel ? activeFg : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildStudentCard(Map<String, dynamic> s) {
    final sid = _asInt(s['student_id']);
    final name = (s['student_name'] ?? s['name'] ?? '-').toString();
    final nis = (s['nis'] ?? '-').toString();
    final nisn = (s['nisn'] ?? '-').toString();
    final cls = _studentClassName(s);
    final male = _isMale(s['sex']);
    final presentCnt = _asInt(s['attendance_present_count']);
    final absentCnt = _asInt(s['attendance_absent_count']);
    final guidanceCount = _asInt(s['guidance_count']);
    final parentName = (s['parent_name'] ?? '').toString().trim();
    final hasPhone = (s['parent_phone'] ?? '').toString().trim().isNotEmpty ||
        (s['phone'] ?? '').toString().trim().isNotEmpty;
    final photoUrl = ApiEndpoints.resolveMediaUrl(s['photo']?.toString());

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Foto, Nama, NIS/NISN, Badge Gender
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: const Color(0xFFEFF6FF),
                backgroundImage: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image')) ? NetworkImage(photoUrl) : null,
                child: (photoUrl.isEmpty || photoUrl.startsWith('data:image'))
                    ? Text(
                        name.isNotEmpty ? name[0].toUpperCase() : 'S',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary),
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textPrimary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'NIS: $nis • NISN: $nisn',
                      style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: male ? const Color(0xFFEFF6FF) : const Color(0xFFFDF2F8),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: male ? const Color(0xFFBFDBFE) : const Color(0xFFFBCFE8)),
                ),
                child: Text(
                  male ? 'L' : 'P',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: male ? const Color(0xFF1B3B6F) : const Color(0xFFBE185D),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Chips Informasi Ringkas (Persis Web: Kelas, Presensi, Bimbingan)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildInfoChip(cls, AppColors.primary, const Color(0xFFEFF6FF), const Color(0xFFBFDBFE)),
              _buildInfoChip(
                '$presentCnt Hadir • $absentCnt Absen',
                absentCnt == 0 ? const Color(0xFF047857) : const Color(0xFFB45309),
                absentCnt == 0 ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
                absentCnt == 0 ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A),
              ),
              _buildInfoChip(
                '$guidanceCount Sesi',
                guidanceCount > 0 ? const Color(0xFF7E22CE) : AppColors.textMuted,
                guidanceCount > 0 ? const Color(0xFFFAF5FF) : const Color(0xFFF1F5F9),
                guidanceCount > 0 ? const Color(0xFFD3DCEB) : AppColors.border,
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Baris Orang Tua / Kontak + Tombol WA (Persis Web)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F5F9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ortu: ${parentName.isNotEmpty ? parentName : 'Wali Murid'}',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        (s['parent_phone'] ?? s['phone'] ?? 'No HP belum ada').toString(),
                        style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                if (hasPhone)
                  InkWell(
                    onTap: () => _handleContactParentStudent(s),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.chat_rounded, size: 13, color: Color(0xFF047857)),
                          const SizedBox(width: 4),
                          Text('WA', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF047857))),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Tombol Aksi (Riwayat + Catat Bimbingan — Persis Web)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showStudentHistoryModal(s),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    backgroundColor: const Color(0xFFF3F5F9),
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.menu_book_outlined, size: 15),
                  label: Text('Riwayat', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _openNewLogModal(presetStudentId: sid),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text('Bimbingan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoChip(String text, Color fg, Color bg, Color border) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: fg),
      ),
    );
  }

  // ===========================================================================
  // TAB 2: JURNAL BIMBINGAN & CATATAN PEMBINAAN (PERSIS WEB)
  // ===========================================================================
  Widget _buildLogsSection() {
    final filtered = _filteredLogs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Toolbar Pencarian + Filter Jenis Bimbingan + Tombol + Bimbingan
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              TextField(
                controller: _searchLogCtrl,
                onChanged: (v) => setState(() => _searchLog = v),
                style: GoogleFonts.plusJakartaSans(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Cari topik bimbingan, nama siswa, atau kendala...',
                  hintStyle: const TextStyle(fontSize: 12),
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  suffixIcon: _searchLog.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchLogCtrl.clear();
                            setState(() => _searchLog = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFFF3F5F9),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _filterType,
                      isExpanded: true,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: const Color(0xFFF3F5F9),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('Semua Jenis Bimbingan', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        ),
                        ..._guidanceTypeOptions.map((opt) => DropdownMenuItem<String>(
                              value: opt['value'],
                              child: Text(opt['label']!, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => setState(() => _filterType = v ?? 'all'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _students.isEmpty ? null : () => _openNewLogModal(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Bimbingan', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (filtered.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                const Icon(Icons.menu_book_outlined, size: 46, color: AppColors.primary),
                const SizedBox(height: 10),
                Text('Belum Ada Catatan Bimbingan', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5)),
                const SizedBox(height: 4),
                Text(
                  'Belum ada rekaman sesi bimbingan yang tercatat. Klik tombol di bawah untuk mencatat sesi pendampingan Anda.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: _students.isEmpty ? null : () => _openNewLogModal(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Catat Sesi Bimbingan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          )
        else
          ...filtered.map(_buildLogCard),
      ],
    );
  }

  Widget _buildLogCard(Map<String, dynamic> log) {
    final logId = _asInt(log['id']);
    final sName = (log['student_name'] ?? 'Siswa').toString();
    final cls = (log['class_name'] ?? 'Siswa').toString();
    final nis = (log['nis'] ?? '-').toString();
    final date = (log['date'] ?? '-').toString();
    final type = (log['guidance_type'] ?? 'Akademik').toString();
    final topic = (log['topic'] ?? '-').toString();
    final problem = (log['problem_description'] ?? '').toString().trim();
    final solution = (log['follow_up_solution'] ?? '').toString().trim();
    final condition = (log['student_condition'] ?? 'Baik').toString();
    final hasParentPhone = (log['parent_phone'] ?? '').toString().trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Jenis Bimbingan + Tanggal + Aksi WA & Hapus
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Text(
                    type,
                    style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.primary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(date, style: GoogleFonts.jetBrainsMono(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
              const Spacer(),
              if (hasParentPhone) ...[
                InkWell(
                  onTap: () => _handleShareLogToParent(log),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: const Icon(Icons.chat_rounded, size: 15, color: Color(0xFF047857)),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              InkWell(
                onTap: () => _handleDeleteLog(logId),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1F2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.delete_outline_rounded, size: 16, color: AppColors.danger),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Nama Siswa + Kelas + Kondisi
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sName, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textPrimary)),
                    Text('$cls • NIS: $nis', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted)),
                  ],
                ),
              ),
              _buildConditionBadge(condition),
            ],
          ),
          const Divider(height: 16),

          // Topik
          Text(topic, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary)),
          if (problem.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F5F9),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(problem, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4)),
            ),
          ],
          if (solution.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.subdirectory_arrow_right_rounded, size: 15, color: AppColors.primary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Tindak Lanjut: $solution',
                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.primaryDark, height: 1.35),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConditionBadge(String condition) {
    Color fg;
    Color bg;
    Color border;

    if (condition == 'Sangat Baik') {
      fg = const Color(0xFF047857);
      bg = const Color(0xFFECFDF5);
      border = const Color(0xFFA7F3D0);
    } else if (condition == 'Perlu Perhatian' || condition == 'Perlu Pantauan') {
      fg = const Color(0xFFB45309);
      bg = const Color(0xFFFFFBEB);
      border = const Color(0xFFFDE68A);
    } else if (condition == 'Kritis' || condition.contains('Khusus')) {
      fg = const Color(0xFFBE123C);
      bg = const Color(0xFFFFF1F2);
      border = const Color(0xFFFECDD3);
    } else {
      fg = const Color(0xFF1B3B6F);
      bg = const Color(0xFFEFF6FF);
      border = const Color(0xFFBFDBFE);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Text(
        condition,
        style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: fg),
      ),
    );
  }
}
