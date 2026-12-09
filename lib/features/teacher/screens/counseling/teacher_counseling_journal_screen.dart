import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/storage_service.dart';
import 'counseling_shared_widgets.dart';

class TeacherCounselingJournalScreen extends StatefulWidget {
  final int initialTab; // 0 = Catatan Konseling, 1 = Kunjungan Rumah
  const TeacherCounselingJournalScreen({super.key, this.initialTab = 0});

  @override
  State<TeacherCounselingJournalScreen> createState() => _TeacherCounselingJournalScreenState();
}

class _TeacherCounselingJournalScreenState extends State<TeacherCounselingJournalScreen>
    with SingleTickerProviderStateMixin {
  static const Color _accentBlue = Color(0xFF1B3B6F);
  static const Color _accentEmerald = Color(0xFF059669);

  static const List<String> _recordCategories = [
    'Kedisiplinan',
    'Pribadi',
    'Sosial',
    'Belajar / Akademik',
    'Karir',
  ];
  static const List<String> _sessionTypes = ['Individu', 'Kelompok', 'Mediasi', 'Konsultasi'];
  static const List<String> _referralSources = [
    'Panggilan Guru BK',
    'Rujukan Wali Kelas',
    'Laporan Guru Mapel',
    'Inisiatif Siswa (Sukarela)',
    'Orang Tua / Wali',
  ];
  static const List<String> _recordStatuses = ['Dalam Pemantauan', 'Selesai', 'Perlu Tindak Lanjut'];
  static const List<String> _confidentialityOptions = [
    'Terbuka untuk Wali Kelas',
    'Rahasia (Khusus BK)',
  ];

  static const List<String> _visitCategories = [
    'Kedisiplinan',
    'Kehadiran / Absensi',
    'Belajar / Akademik',
    'Pribadi',
    'Sosial',
    'Ekonomi / Keluarga',
  ];
  static const List<String> _visitStatuses = [
    'Direncanakan',
    'Terlaksana',
    'Tuntas / Selesai',
    'Dijadwalkan Ulang',
  ];
  static const List<String> _parentRelations = [
    'Orang Tua (Ayah & Ibu)',
    'Ayah Kandung',
    'Ibu Kandung',
    'Wali Murid / Kerabat',
  ];

  late TabController _tabController;
  BkAcademicYearInfo _ay = const BkAcademicYearInfo();
  Map<String, dynamic> _schoolProfile = {};
  String _teacherId = '';
  String _teacherName = '';
  List<BkStudentOption> _studentOptions = [];
  List<BkStudentOption> _allStudentOptions = [];

  // Tab 1: Catatan Konseling
  bool _loadingRecords = true;
  List<Map<String, dynamic>> _records = [];
  Map<String, dynamic> _recordStats = {};
  String _recCategory = 'all';
  String _recStatus = 'all';
  final TextEditingController _recSearchCtrl = TextEditingController();

  // Tab 2: Kunjungan Rumah
  bool _loadingVisits = true;
  List<Map<String, dynamic>> _visits = [];
  Map<String, dynamic> _visitStats = {};
  String _visitCategory = 'all';
  String _visitStatus = 'all';
  final TextEditingController _visitSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _initAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _recSearchCtrl.dispose();
    _visitSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAll() async {
    final user = await StorageService.getUser();
    _teacherId = user?['id']?.toString() ?? '';
    _teacherName = user?['name']?.toString() ?? 'Guru BK';
    final results = await Future.wait([
      BkHelper.fetchActiveAcademicYear(),
      BkHelper.fetchSchoolProfile(),
    ]);
    _ay = results[0] as BkAcademicYearInfo;
    _schoolProfile = results[1] as Map<String, dynamic>;

    await Future.wait([
      _fetchRecords(),
      _fetchVisits(),
      _loadStudentOptions(),
    ]);
  }

  Future<void> _loadStudentOptions() async {
    final opts = await BkHelper.fetchStudentOptions(
      teacherId: _teacherId,
      academicYearId: _ay.id,
    );
    if (mounted) setState(() => _studentOptions = opts);
  }

  Future<void> _fetchRecords() async {
    if (mounted) setState(() => _loadingRecords = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingRecords(
          teacherId: _teacherId,
          academicYearId: _ay.id,
          category: _recCategory,
          status: _recStatus,
          search: _recSearchCtrl.text.trim(),
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _records = (decoded['records'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            _recordStats = decoded['stats'] is Map<String, dynamic>
                ? Map<String, dynamic>.from(decoded['stats'])
                : {};
          });
        }
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loadingRecords = false);
    }
  }

  Future<void> _fetchVisits() async {
    if (mounted) setState(() => _loadingVisits = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingHomeVisits(
          teacherId: _teacherId,
          academicYearId: _ay.id,
          category: _visitCategory,
          status: _visitStatus,
          search: _visitSearchCtrl.text.trim(),
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _visits = (decoded['visits'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            _visitStats = decoded['stats'] is Map<String, dynamic>
                ? Map<String, dynamic>.from(decoded['stats'])
                : {};
          });
        }
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loadingVisits = false);
    }
  }

  Color _recordStatusColor(String? status) {
    final s = (status ?? '').toLowerCase();
    if (s.contains('selesai')) return AppColors.success;
    if (s.contains('tindak')) return AppColors.warning;
    return _accentBlue;
  }

  Color _visitStatusColor(String? status) {
    final s = (status ?? '').toLowerCase();
    if (s.contains('tuntas') || s.contains('selesai')) return AppColors.success;
    if (s.contains('terlaksana')) return _accentBlue;
    if (s.contains('ulang')) return AppColors.danger;
    return AppColors.warning;
  }

  // =========================================================================
  // MODAL FORM & DETAIL: CATATAN KONSELING (BAP)
  // =========================================================================
  Future<void> _openRecordForm({Map<String, dynamic>? existing}) async {
    if (_studentOptions.isEmpty) await _loadStudentOptions();
    if (!mounted) return;

    final isEdit = existing != null;
    int? studentId = isEdit ? BkHelper.asInt(existing['student_id']) : null;
    String studentLabel = isEdit
        ? '${existing['student_name'] ?? '-'} (${existing['class_name'] ?? '-'})'
        : '';

    final bapCtrl = TextEditingController(text: isEdit ? (existing['bap_number']?.toString() ?? '') : '');
    final dateCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['date'], BkHelper.todayIso()) : BkHelper.todayIso(),
    );
    final timeCtrl = TextEditingController(text: isEdit ? BkHelper.cleanStr(existing['session_time'], '08:30 WIB') : '08:30 WIB');
    final locCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['location'], 'Ruang Bimbingan Konseling (BK)') : 'Ruang Bimbingan Konseling (BK)',
    );
    final attendeesCtrl = TextEditingController(
      text: isEdit
          ? BkHelper.cleanStr(existing['attendees'], 'Konseli (Siswa) dan $_teacherName (Guru BK)')
          : 'Konseli (Siswa) dan $_teacherName (Guru BK)',
    );
    final problemCtrl = TextEditingController(text: isEdit ? (existing['problem_summary']?.toString() ?? '') : '');
    final statementCtrl = TextEditingController(text: isEdit ? (existing['student_statement']?.toString() ?? '') : '');
    final resultCtrl = TextEditingController(text: isEdit ? (existing['counseling_result']?.toString() ?? '') : '');
    final followUpCtrl = TextEditingController(
      text: isEdit
          ? (existing['follow_up_plan']?.toString() ?? '')
          : 'Pemantauan perkembangan perilaku dan komitmen siswa secara berkala.',
    );

    String sessionType = isEdit && _sessionTypes.contains(existing['session_type'])
        ? existing['session_type'].toString()
        : 'Individu';
    String category = isEdit && _recordCategories.contains(existing['category'])
        ? existing['category'].toString()
        : 'Kedisiplinan';
    String referral = isEdit && _referralSources.contains(existing['referral_source'])
        ? existing['referral_source'].toString()
        : 'Panggilan Guru BK';
    String status = isEdit && _recordStatuses.contains(existing['status'])
        ? existing['status'].toString()
        : 'Dalam Pemantauan';
    String confidentiality = isEdit && _confidentialityOptions.contains(existing['confidentiality'])
        ? existing['confidentiality'].toString()
        : 'Terbuka untuk Wali Kelas';

    List<BkStudentOption> selectedStudents = [];
    List<Map<String, dynamic>> studentViolations = [];
    bool loadingViols = false;
    bool saving = false;

    bool isMultiSession() => !isEdit && (sessionType == 'Kelompok' || sessionType == 'Mediasi');

    Future<List<BkStudentOption>?> showMultiStudentPicker(List<BkStudentOption> currentSelected) async {
      if (_allStudentOptions.isEmpty) {
        final allOpts = await BkHelper.fetchStudentOptions(
          teacherId: _teacherId,
          academicYearId: _ay.id,
          allSchoolStudents: true,
        );
        if (mounted) {
          setState(() => _allStudentOptions = allOpts);
        }
      }
      if (!mounted) return null;
      final sourceList = _allStudentOptions.isNotEmpty ? _allStudentOptions : _studentOptions;
      final selectedIds = currentSelected.map((s) => s.id).toSet();
      final searchCtrl = TextEditingController();
      return showDialog<List<BkStudentOption>>(
        context: context,
        builder: (dCtx) => StatefulBuilder(
          builder: (dCtx, setDialogState) {
            final q = searchCtrl.text.trim().toLowerCase();
            final filtered = sourceList.where((s) {
              if (q.isEmpty) return true;
              return s.name.toLowerCase().contains(q) ||
                  s.nis.toLowerCase().contains(q) ||
                  s.className.toLowerCase().contains(q);
            }).toList();
            return Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 540, maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Pilih Peserta Didik (${selectedIds.length} dipilih)',
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(dCtx),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                      child: TextField(
                        controller: searchCtrl,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: bkInputDecoration('Cari nama, NIS, atau kelas...', prefixIcon: Icons.search_rounded),
                      ),
                    ),
                    const Divider(height: 1, color: AppColors.border),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                'Siswa tidak ditemukan.',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                              ),
                            )
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                              itemBuilder: (_, idx) {
                                final st = filtered[idx];
                                final checked = selectedIds.contains(st.id);
                                return CheckboxListTile(
                                  dense: true,
                                  value: checked,
                                  activeColor: _accentBlue,
                                  title: Text(
                                    st.name,
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600, fontSize: 13),
                                  ),
                                  subtitle: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Kelas ${st.className} • NIS ${st.nis}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                      ),
                                      if (!st.isAssigned)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: AppColors.warning.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(99),
                                          ),
                                          child: Text(
                                            'Lintas Binaan',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.bold,
                                              color: const Color(0xFFB45309),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  onChanged: (v) {
                                    setDialogState(() {
                                      if (v == true) {
                                        selectedIds.add(st.id);
                                      } else {
                                        selectedIds.remove(st.id);
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                    ),
                    const Divider(height: 1, color: AppColors.border),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(dCtx),
                              child: const Text('Batal'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                final picked = sourceList.where((s) => selectedIds.contains(s.id)).toList();
                                Navigator.pop(dCtx, picked);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _accentBlue,
                                foregroundColor: Colors.white,
                              ),
                              child: Text('Pilih (${selectedIds.length})'),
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
        ),
      );
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 650, maxWidth: 500),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: _accentBlue.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.forum_outlined, color: _accentBlue, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isEdit ? 'Edit Catatan Konseling' : 'Buat Catatan Konseling',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                        ),
                      ),
                      IconButton(
                        onPressed: saving ? null : () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.border),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Jenis Sesi & Bidang / Kategori di posisi paling atas
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: sessionType,
                                isExpanded: true,
                                decoration: bkInputDecoration('Jenis Sesi'),
                                items: _sessionTypes.map((e) => DropdownMenuItem(value: e, child: Text(e, overflow: TextOverflow.ellipsis))).toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setModalState(() {
                                      sessionType = v;
                                      if (isMultiSession()) {
                                        if (studentId != null && selectedStudents.every((s) => s.id != studentId)) {
                                          final match = _studentOptions.where((s) => s.id == studentId).toList();
                                          if (match.isNotEmpty) selectedStudents.add(match.first);
                                        }
                                      } else if (selectedStudents.isNotEmpty && studentId == null) {
                                        final first = selectedStudents.first;
                                        studentId = first.id;
                                        studentLabel = '${first.name} (${first.className} • NIS ${first.nis})';
                                      }
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: category,
                                isExpanded: true,
                                decoration: bkInputDecoration('Bidang / Kategori'),
                                items: _recordCategories.map((e) => DropdownMenuItem(value: e, child: Text(e, overflow: TextOverflow.ellipsis))).toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => category = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // 2. Pemilihan Peserta Didik (Multi-Select untuk Kelompok / Mediasi)
                        if (isMultiSession()) ...[
                          InkWell(
                            onTap: () async {
                              final picked = await showMultiStudentPicker(selectedStudents);
                              if (picked != null) {
                                setModalState(() => selectedStudents = picked);
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: InputDecorator(
                              decoration: bkInputDecoration(
                                'Peserta Didik ($sessionType — Bisa Pilih Beberapa) *',
                                prefixIcon: Icons.groups_outlined,
                              ),
                              child: Text(
                                selectedStudents.isEmpty
                                    ? 'Ketuk untuk memilih beberapa siswa...'
                                    : '${selectedStudents.length} siswa dipilih (ketuk untuk ubah)',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  fontWeight: selectedStudents.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                                  color: selectedStudents.isNotEmpty ? AppColors.textPrimary : AppColors.textMuted,
                                ),
                              ),
                            ),
                          ),
                          if (selectedStudents.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: selectedStudents.map((st) {
                                return Chip(
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: st.isAssigned
                                      ? _accentBlue.withValues(alpha: 0.08)
                                      : AppColors.warning.withValues(alpha: 0.12),
                                  side: BorderSide(
                                    color: st.isAssigned
                                        ? _accentBlue.withValues(alpha: 0.25)
                                        : AppColors.warning.withValues(alpha: 0.4),
                                  ),
                                  label: Text(
                                    '${st.name} (${st.className})${st.isAssigned ? '' : ' • Lintas Binaan'}',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: st.isAssigned ? _accentBlue : const Color(0xFFB45309),
                                    ),
                                  ),
                                  deleteIcon: const Icon(Icons.close_rounded, size: 15, color: _accentBlue),
                                  onDeleted: () {
                                    setModalState(() {
                                      selectedStudents.removeWhere((x) => x.id == st.id);
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ] else ...[
                          InkWell(
                            onTap: () async {
                              final picked = await showBkStudentPickerDialog(
                                context,
                                students: _studentOptions,
                                selectedStudentId: studentId,
                                title: 'Pilih Peserta Didik (Konseli)',
                              );
                              if (picked != null) {
                                setModalState(() {
                                  studentId = picked.id;
                                  studentLabel = '${picked.name} (${picked.className} • NIS ${picked.nis})';
                                  loadingViols = true;
                                });
                                final sum = await BkHelper.fetchStudentSummary(picked.id);
                                if (context.mounted) {
                                  setModalState(() {
                                    studentViolations = (sum?['violations'] as List<dynamic>? ?? [])
                                        .whereType<Map<String, dynamic>>()
                                        .toList();
                                    loadingViols = false;
                                  });
                                }
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: InputDecorator(
                              decoration: bkInputDecoration('Peserta Didik (Konseli) *', prefixIcon: Icons.person_outline_rounded),
                              child: Text(
                                studentLabel.isNotEmpty ? studentLabel : 'Ketuk untuk mencari & memilih siswa...',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  fontWeight: studentLabel.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                                  color: studentLabel.isNotEmpty ? AppColors.textPrimary : AppColors.textMuted,
                                ),
                              ),
                            ),
                          ),
                          if (loadingViols)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: LinearProgressIndicator(minHeight: 3),
                            )
                          else if (studentViolations.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Referensi Riwayat Pelanggaran Siswa (${studentViolations.length}):',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: const Color(0xFF92400E),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  ...studentViolations.take(3).map(
                                        (v) => Text(
                                          '• ${BkHelper.formatDateIndo(v['date']?.toString())}: ${v['title'] ?? '-'}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF78350F)),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ],
                        ],
                        const SizedBox(height: 12),

                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: dateCtrl,
                                readOnly: true,
                                onTap: () async {
                                  final init = DateTime.tryParse(dateCtrl.text) ?? DateTime.now();
                                  final p = await showDatePicker(
                                    context: context,
                                    initialDate: init,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2035),
                                  );
                                  if (p != null) {
                                    setModalState(() {
                                      dateCtrl.text =
                                          '${p.year.toString().padLeft(4, '0')}-${p.month.toString().padLeft(2, '0')}-${p.day.toString().padLeft(2, '0')}';
                                    });
                                  }
                                },
                                decoration: bkInputDecoration('Tanggal *'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: timeCtrl,
                                decoration: bkInputDecoration('Waktu Sesi'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        TextField(
                          controller: bapCtrl,
                          decoration: bkInputDecoration('Kode Layanan (Opsional)', hint: 'Otomatis jika dikosongkan'),
                        ),
                        const SizedBox(height: 10),

                        DropdownButtonFormField<String>(
                          initialValue: referral,
                          decoration: bkInputDecoration('Sumber Rujukan'),
                          items: _referralSources.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => referral = v);
                          },
                        ),
                        const SizedBox(height: 10),

                        TextField(controller: locCtrl, decoration: bkInputDecoration('Lokasi Pelaksanaan')),
                        const SizedBox(height: 10),
                        TextField(controller: attendeesCtrl, decoration: bkInputDecoration('Pihak yang Hadir')),
                        const SizedBox(height: 10),
                        TextField(
                          controller: problemCtrl,
                          maxLines: 3,
                          decoration: bkInputDecoration('Pokok Permasalahan *', hint: 'Deskripsikan inti masalah yang dibahas...'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: statementCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Pernyataan / Tanggapan Siswa'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: resultCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Hasil Konseling & Kesepakatan'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: followUpCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Rencana Tindak Lanjut'),
                        ),
                        const SizedBox(height: 10),

                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: status,
                                decoration: bkInputDecoration('Status'),
                                items: _recordStatuses.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => status = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: confidentiality,
                                isExpanded: true,
                                decoration: bkInputDecoration('Kerahasiaan'),
                                items: _confidentialityOptions.map((e) => DropdownMenuItem(value: e, child: Text(e, overflow: TextOverflow.ellipsis))).toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => confidentiality = v);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, color: AppColors.border),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: saving ? null : () => Navigator.pop(ctx),
                          child: const Text('Batal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (isMultiSession()) {
                                    if (selectedStudents.isEmpty) {
                                      ScaffoldMessenger.of(this.context).showSnackBar(
                                        const SnackBar(content: Text('Pilih minimal satu peserta didik terlebih dahulu.')),
                                      );
                                      return;
                                    }
                                  } else if (studentId == null) {
                                    ScaffoldMessenger.of(this.context).showSnackBar(
                                      const SnackBar(content: Text('Pilih peserta didik terlebih dahulu.')),
                                    );
                                    return;
                                  }
                                  if (problemCtrl.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(this.context).showSnackBar(
                                      const SnackBar(content: Text('Pokok permasalahan wajib diisi.')),
                                    );
                                    return;
                                  }
                                  setModalState(() => saving = true);
                                  try {
                                    if (isMultiSession()) {
                                      int savedCount = 0;
                                      String? lastError;
                                      for (final st in selectedStudents) {
                                        final payload = {
                                          'bap_number': bapCtrl.text.trim(),
                                          'date': dateCtrl.text.trim(),
                                          'session_time': timeCtrl.text.trim(),
                                          'location': locCtrl.text.trim(),
                                          'student_id': st.id,
                                          'counselor_id': int.tryParse(_teacherId),
                                          'academic_year_id': _ay.id,
                                          'session_type': sessionType,
                                          'category': category,
                                          'referral_source': referral,
                                          'attendees': attendeesCtrl.text.trim(),
                                          'problem_summary': problemCtrl.text.trim(),
                                          'student_statement': statementCtrl.text.trim(),
                                          'counseling_result': resultCtrl.text.trim(),
                                          'follow_up_plan': followUpCtrl.text.trim(),
                                          'status': status,
                                          'confidentiality': confidentiality,
                                        };
                                        final res = await ApiService.post(ApiEndpoints.counselingRecordsSubmit, payload);
                                        if (res.statusCode >= 200 && res.statusCode < 300) {
                                          savedCount++;
                                        } else {
                                          try {
                                            lastError = jsonDecode(res.body)['error']?.toString();
                                          } catch (_) {}
                                        }
                                      }
                                      if (savedCount > 0) {
                                        if (ctx.mounted) Navigator.pop(ctx);
                                        if (mounted) {
                                          ScaffoldMessenger.of(this.context).showSnackBar(
                                            SnackBar(
                                              backgroundColor: AppColors.success,
                                              content: Text('Catatan konseling $sessionType tersimpan untuk $savedCount siswa.'),
                                            ),
                                          );
                                        }
                                        _fetchRecords();
                                      } else if (mounted) {
                                        ScaffoldMessenger.of(this.context).showSnackBar(
                                          SnackBar(
                                            backgroundColor: AppColors.danger,
                                            content: Text(lastError ?? 'Gagal menyimpan catatan konseling.'),
                                          ),
                                        );
                                      }
                                      return;
                                    }

                                    final payload = {
                                      'bap_number': bapCtrl.text.trim(),
                                      'date': dateCtrl.text.trim(),
                                      'session_time': timeCtrl.text.trim(),
                                      'location': locCtrl.text.trim(),
                                      'student_id': studentId,
                                      'counselor_id': int.tryParse(_teacherId),
                                      'academic_year_id': _ay.id,
                                      'session_type': sessionType,
                                      'category': category,
                                      'referral_source': referral,
                                      'attendees': attendeesCtrl.text.trim(),
                                      'problem_summary': problemCtrl.text.trim(),
                                      'student_statement': statementCtrl.text.trim(),
                                      'counseling_result': resultCtrl.text.trim(),
                                      'follow_up_plan': followUpCtrl.text.trim(),
                                      'status': status,
                                      'confidentiality': confidentiality,
                                    };
                                    final res = isEdit
                                        ? await ApiService.put(
                                            ApiEndpoints.counselingRecordById(BkHelper.asInt(existing['id'])),
                                            payload,
                                          )
                                        : await ApiService.post(ApiEndpoints.counselingRecordsSubmit, payload);

                                    if (res.statusCode >= 200 && res.statusCode < 300) {
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      if (mounted) {
                                        ScaffoldMessenger.of(this.context).showSnackBar(
                                          SnackBar(
                                            backgroundColor: AppColors.success,
                                            content: Text(
                                              isEdit ? 'Catatan konseling diperbarui.' : 'Catatan konseling baru disimpan.',
                                            ),
                                          ),
                                        );
                                      }
                                      _fetchRecords();
                                    } else {
                                      final body = jsonDecode(res.body);
                                      if (mounted) {
                                        ScaffoldMessenger.of(this.context).showSnackBar(
                                          SnackBar(
                                            backgroundColor: AppColors.danger,
                                            content: Text(body['error']?.toString() ?? 'Gagal menyimpan catatan.'),
                                          ),
                                        );
                                      }
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(this.context).showSnackBar(
                                        SnackBar(backgroundColor: AppColors.danger, content: Text('Error: $e')),
                                      );
                                    }
                                  } finally {
                                    if (context.mounted) setModalState(() => saving = false);
                                  }
                                },
                          style: ElevatedButton.styleFrom(backgroundColor: _accentBlue, foregroundColor: Colors.white, elevation: 0),
                          icon: saving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.save_rounded, size: 17),
                          label: Text(isEdit ? 'Perbarui' : 'Simpan', style: const TextStyle(fontWeight: FontWeight.bold)),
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

  void _showRecordDetail(Map<String, dynamic> rec) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          BkHelper.cleanStr(rec['bap_number'], 'Catatan Konseling'),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: _accentBlue),
                        ),
                        Text(
                          '${rec['student_name'] ?? '-'} • Kelas ${rec['class_name'] ?? '-'}',
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 20)),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  BkBadge(label: rec['session_type']?.toString() ?? 'Individu', color: _accentBlue),
                  BkBadge(label: rec['category']?.toString() ?? '-', color: const Color(0xFF1B3B6F)),
                  BkBadge(label: rec['status']?.toString() ?? '-', color: _recordStatusColor(rec['status']?.toString())),
                ],
              ),
              const Divider(height: 20, color: AppColors.border),
              bkDetailRow('Tanggal & Waktu', '${BkHelper.formatDateIndo(rec['date']?.toString(), longMonth: true)} • ${rec['session_time'] ?? '-'}'),
              bkDetailRow('Lokasi', BkHelper.cleanStr(rec['location'], '-')),
              bkDetailRow('Rujukan', BkHelper.cleanStr(rec['referral_source'], '-')),
              bkDetailRow('Pihak Hadir', BkHelper.cleanStr(rec['attendees'], '-')),
              bkDetailRow('Kerahasiaan', BkHelper.cleanStr(rec['confidentiality'], '-')),
              const SizedBox(height: 10),
              _sectionBox('Pokok Permasalahan', BkHelper.cleanStr(rec['problem_summary'], '-')),
              _sectionBox('Pernyataan Siswa', BkHelper.cleanStr(rec['student_statement'], '-')),
              _sectionBox('Hasil & Kesepakatan', BkHelper.cleanStr(rec['counseling_result'], '-')),
              _sectionBox('Rencana Tindak Lanjut', BkHelper.cleanStr(rec['follow_up_plan'], '-')),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final msg = await BkHelper.exportCounselingRecordPdf(rec, _schoolProfile);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal ekspor PDF: $e')),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('Cetak PDF', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: _accentBlue, foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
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

  Future<void> _deleteRecord(Map<String, dynamic> rec) async {
    final ok = await showBkConfirmDeleteDialog(
      context,
      title: 'Hapus Catatan Konseling?',
      message: 'Hapus catatan ${rec['bap_number'] ?? ''} atas nama ${rec['student_name'] ?? '-'}?',
    );
    if (!ok) return;
    try {
      final res = await ApiService.delete(ApiEndpoints.counselingRecordById(BkHelper.asInt(rec['id'])));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: AppColors.success, content: Text('Catatan konseling dihapus.')),
          );
        }
        _fetchRecords();
      }
    } catch (_) {}
  }

  // =========================================================================
  // MODAL FORM & DETAIL: KUNJUNGAN RUMAH (HOME VISIT)
  // =========================================================================
  Future<void> _openVisitForm({Map<String, dynamic>? existing}) async {
    if (_studentOptions.isEmpty) await _loadStudentOptions();
    if (!mounted) return;

    final isEdit = existing != null;
    int? studentId = isEdit ? BkHelper.asInt(existing['student_id']) : null;
    String studentLabel = isEdit
        ? '${existing['student_name'] ?? '-'} (${existing['class_name'] ?? '-'})'
        : '';

    final dateCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['visit_date'], BkHelper.todayIso()) : BkHelper.todayIso(),
    );
    final timeCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['visit_time'], '09:00 - 10:30 WIB') : '09:00 - 10:30 WIB',
    );
    final officersCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['officers'], '$_teacherName (Guru BK) & Wali Kelas') : '$_teacherName (Guru BK) & Wali Kelas',
    );
    final parentMetCtrl = TextEditingController(text: isEdit ? (existing['parent_met']?.toString() ?? '') : '');
    final parentPhoneCtrl = TextEditingController(text: isEdit ? (existing['parent_phone']?.toString() ?? '') : '');
    final addressCtrl = TextEditingController(text: isEdit ? (existing['visit_address']?.toString() ?? '') : '');
    final purposeCtrl = TextEditingController(text: isEdit ? (existing['visit_purpose']?.toString() ?? '') : '');
    final obsCtrl = TextEditingController(text: isEdit ? (existing['observation_notes']?.toString() ?? '') : '');
    final interviewCtrl = TextEditingController(text: isEdit ? (existing['interview_result']?.toString() ?? '') : '');
    final followUpCtrl = TextEditingController(
      text: isEdit
          ? (existing['follow_up_plan']?.toString() ?? '')
          : 'Pemantauan perkembangan kehadiran dan perilaku siswa di sekolah bersama orang tua.',
    );

    String category = isEdit && _visitCategories.contains(existing['category'])
        ? existing['category'].toString()
        : 'Kedisiplinan';
    String relation = isEdit && _parentRelations.contains(existing['parent_relation'])
        ? existing['parent_relation'].toString()
        : 'Orang Tua (Ayah & Ibu)';
    String status = isEdit && _visitStatuses.contains(existing['status'])
        ? existing['status'].toString()
        : 'Terlaksana';
    bool saving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 650, maxWidth: 500),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: _accentEmerald.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.home_work_outlined, color: _accentEmerald, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isEdit ? 'Edit Kunjungan Rumah' : 'Catat Kunjungan Rumah (Home Visit)',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                        ),
                      ),
                      IconButton(
                        onPressed: saving ? null : () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.border),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          onTap: () async {
                            final picked = await showBkStudentPickerDialog(
                              context,
                              students: _studentOptions,
                              selectedStudentId: studentId,
                            );
                            if (picked != null) {
                              setModalState(() {
                                studentId = picked.id;
                                studentLabel = '${picked.name} (${picked.className} • NIS ${picked.nis})';
                                if (picked.parentName.isNotEmpty) parentMetCtrl.text = picked.parentName;
                                if (picked.parentPhone.isNotEmpty) parentPhoneCtrl.text = picked.parentPhone;
                                if (picked.parentAddress.isNotEmpty) addressCtrl.text = picked.parentAddress;
                              });
                              final sum = await BkHelper.fetchStudentSummary(picked.id);
                              final stInfo = sum?['student'] as Map<String, dynamic>?;
                              if (stInfo != null && context.mounted) {
                                setModalState(() {
                                  final pName = BkHelper.cleanStr(stInfo['parent_name']);
                                  final pPhone = BkHelper.cleanStr(stInfo['parent_phone']);
                                  final pAddr = BkHelper.cleanStr(stInfo['parent_address']);
                                  if (pName.isNotEmpty) parentMetCtrl.text = pName;
                                  if (pPhone.isNotEmpty) parentPhoneCtrl.text = pPhone;
                                  if (pAddr.isNotEmpty) addressCtrl.text = pAddr;
                                });
                              }
                            }
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: bkInputDecoration('Peserta Didik *', prefixIcon: Icons.person_outline_rounded),
                            child: Text(
                              studentLabel.isNotEmpty ? studentLabel : 'Ketuk untuk mencari & memilih siswa...',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: studentLabel.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                                color: studentLabel.isNotEmpty ? AppColors.textPrimary : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: dateCtrl,
                                readOnly: true,
                                onTap: () async {
                                  final init = DateTime.tryParse(dateCtrl.text) ?? DateTime.now();
                                  final p = await showDatePicker(
                                    context: context,
                                    initialDate: init,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2035),
                                  );
                                  if (p != null) {
                                    setModalState(() {
                                      dateCtrl.text =
                                          '${p.year.toString().padLeft(4, '0')}-${p.month.toString().padLeft(2, '0')}-${p.day.toString().padLeft(2, '0')}';
                                    });
                                  }
                                },
                                decoration: bkInputDecoration('Tanggal Kunjungan *'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(controller: timeCtrl, decoration: bkInputDecoration('Waktu')),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: category,
                                isExpanded: true,
                                decoration: bkInputDecoration('Kategori'),
                                items: _visitCategories.map((e) => DropdownMenuItem(value: e, child: Text(e, overflow: TextOverflow.ellipsis))).toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => category = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: status,
                                isExpanded: true,
                                decoration: bkInputDecoration('Status'),
                                items: _visitStatuses.map((e) => DropdownMenuItem(value: e, child: Text(e, overflow: TextOverflow.ellipsis))).toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => status = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        TextField(controller: officersCtrl, decoration: bkInputDecoration('Petugas Kunjungan')),
                        const SizedBox(height: 10),
                        TextField(controller: parentMetCtrl, decoration: bkInputDecoration('Nama Orang Tua / Wali Ditemui')),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: relation,
                                isExpanded: true,
                                decoration: bkInputDecoration('Hubungan'),
                                items: _parentRelations.map((e) => DropdownMenuItem(value: e, child: Text(e, overflow: TextOverflow.ellipsis))).toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => relation = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(controller: parentPhoneCtrl, decoration: bkInputDecoration('No. HP Ortu')),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(controller: addressCtrl, maxLines: 2, decoration: bkInputDecoration('Alamat Kunjungan')),
                        const SizedBox(height: 10),
                        TextField(
                          controller: purposeCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Tujuan / Latar Belakang Kunjungan *'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: obsCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Catatan Observasi Kondisi Keluarga'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: interviewCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Hasil Wawancara & Kesepakatan'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: followUpCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Rencana Tindak Lanjut'),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, color: AppColors.border),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: saving ? null : () => Navigator.pop(ctx),
                          child: const Text('Batal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (studentId == null) {
                                    ScaffoldMessenger.of(this.context).showSnackBar(
                                      const SnackBar(content: Text('Pilih peserta didik terlebih dahulu.')),
                                    );
                                    return;
                                  }
                                  if (purposeCtrl.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(this.context).showSnackBar(
                                      const SnackBar(content: Text('Tujuan / latar belakang kunjungan wajib diisi.')),
                                    );
                                    return;
                                  }
                                  setModalState(() => saving = true);
                                  try {
                                    final payload = {
                                      'visit_date': dateCtrl.text.trim(),
                                      'visit_time': timeCtrl.text.trim(),
                                      'student_id': studentId,
                                      'counselor_id': int.tryParse(_teacherId),
                                      'academic_year_id': _ay.id,
                                      'category': category,
                                      'officers': officersCtrl.text.trim(),
                                      'parent_met': parentMetCtrl.text.trim(),
                                      'parent_relation': relation,
                                      'parent_phone': parentPhoneCtrl.text.trim(),
                                      'visit_address': addressCtrl.text.trim(),
                                      'visit_purpose': purposeCtrl.text.trim(),
                                      'observation_notes': obsCtrl.text.trim(),
                                      'interview_result': interviewCtrl.text.trim(),
                                      'follow_up_plan': followUpCtrl.text.trim(),
                                      'status': status,
                                    };
                                    final res = isEdit
                                        ? await ApiService.put(
                                            ApiEndpoints.counselingHomeVisitById(BkHelper.asInt(existing['id'])),
                                            payload,
                                          )
                                        : await ApiService.post(ApiEndpoints.counselingHomeVisitsSubmit, payload);

                                    if (res.statusCode >= 200 && res.statusCode < 300) {
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      if (mounted) {
                                        ScaffoldMessenger.of(this.context).showSnackBar(
                                          SnackBar(
                                            backgroundColor: AppColors.success,
                                            content: Text(
                                              isEdit ? 'Data Home Visit diperbarui.' : 'Data Kunjungan Rumah disimpan.',
                                            ),
                                          ),
                                        );
                                      }
                                      _fetchVisits();
                                    } else {
                                      final body = jsonDecode(res.body);
                                      if (mounted) {
                                        ScaffoldMessenger.of(this.context).showSnackBar(
                                          SnackBar(
                                            backgroundColor: AppColors.danger,
                                            content: Text(body['error']?.toString() ?? 'Gagal menyimpan data.'),
                                          ),
                                        );
                                      }
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(this.context).showSnackBar(
                                        SnackBar(backgroundColor: AppColors.danger, content: Text('Error: $e')),
                                      );
                                    }
                                  } finally {
                                    if (context.mounted) setModalState(() => saving = false);
                                  }
                                },
                          style: ElevatedButton.styleFrom(backgroundColor: _accentEmerald, foregroundColor: Colors.white, elevation: 0),
                          icon: saving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.save_rounded, size: 17),
                          label: Text(isEdit ? 'Perbarui' : 'Simpan', style: const TextStyle(fontWeight: FontWeight.bold)),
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

  void _showVisitDetail(Map<String, dynamic> visit) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          BkHelper.cleanStr(visit['visit_code'], 'Laporan Home Visit'),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: _accentEmerald),
                        ),
                        Text(
                          '${visit['student_name'] ?? '-'} • Kelas ${visit['class_name'] ?? '-'}',
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 20)),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  BkBadge(label: visit['category']?.toString() ?? '-', color: _accentEmerald),
                  BkBadge(label: visit['status']?.toString() ?? '-', color: _visitStatusColor(visit['status']?.toString())),
                ],
              ),
              const Divider(height: 20, color: AppColors.border),
              bkDetailRow('Tanggal & Waktu', '${BkHelper.formatDateIndo(visit['visit_date']?.toString(), longMonth: true)} • ${visit['visit_time'] ?? '-'}'),
              bkDetailRow('Petugas', BkHelper.cleanStr(visit['officers'], '-')),
              bkDetailRow('Orang Tua / Wali', '${BkHelper.cleanStr(visit['parent_met'], '-')} (${BkHelper.cleanStr(visit['parent_relation'], '-')})'),
              bkDetailRow('No. HP Ortu', BkHelper.cleanStr(visit['parent_phone'], '-')),
              bkDetailRow('Alamat', BkHelper.cleanStr(visit['visit_address'], '-')),
              const SizedBox(height: 10),
              _sectionBox('Tujuan Kunjungan', BkHelper.cleanStr(visit['visit_purpose'], '-')),
              _sectionBox('Observasi Kondisi Keluarga', BkHelper.cleanStr(visit['observation_notes'], '-')),
              _sectionBox('Hasil Wawancara', BkHelper.cleanStr(visit['interview_result'], '-')),
              _sectionBox('Rencana Tindak Lanjut', BkHelper.cleanStr(visit['follow_up_plan'], '-')),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final msg = await BkHelper.exportHomeVisitPdf(visit, _schoolProfile);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal ekspor PDF: $e')),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('Cetak PDF', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: _accentEmerald, foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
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

  Future<void> _deleteVisit(Map<String, dynamic> visit) async {
    final ok = await showBkConfirmDeleteDialog(
      context,
      title: 'Hapus Data Kunjungan Rumah?',
      message: 'Hapus data home visit atas nama ${visit['student_name'] ?? '-'}?',
    );
    if (!ok) return;
    try {
      final res = await ApiService.delete(ApiEndpoints.counselingHomeVisitById(BkHelper.asInt(visit['id'])));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: AppColors.success, content: Text('Data kunjungan rumah dihapus.')),
          );
        }
        _fetchVisits();
      }
    } catch (_) {}
  }

  Widget _sectionBox(String heading, String body) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(heading, style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
          const SizedBox(height: 3),
          Text(body, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textPrimary, height: 1.4)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeTab = _tabController.index;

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
              'Jurnal Konseling BK',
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
            onPressed: () {
              if (activeTab == 0) {
                _fetchRecords();
              } else {
                _fetchVisits();
              }
            },
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.72),
          labelStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
          tabs: [
            Tab(text: 'Catatan Konseling (${_records.length})'),
            Tab(text: 'Kunjungan Rumah (${_visits.length})'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          if (activeTab == 0) {
            _openRecordForm();
          } else {
            _openVisitForm();
          }
        },
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(
          activeTab == 0 ? 'Buat Catatan Konseling' : 'Catat Home Visit',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildRecordsTab(),
          _buildVisitsTab(),
        ],
      ),
    );
  }

  Widget _buildRecordsTab() {
    return RefreshIndicator(
      onRefresh: _fetchRecords,
      child: _loadingRecords
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [
                BkKpiGrid2x2(
                  children: [
                    BkStatCard(
                      label: 'Total Layanan',
                      value: '${BkHelper.asInt(_recordStats['total_records'], _records.length)}',
                      unit: 'Sesi',
                      subtitle: '${BkHelper.asInt(_recordStats['total_individual'])} individu',
                      icon: Icons.forum_outlined,
                      color: _accentBlue,
                    ),
                    BkStatCard(
                      label: 'Kedisiplinan',
                      value: '${BkHelper.asInt(_recordStats['total_discipline'])}',
                      unit: 'Sesi',
                      subtitle: 'Kasus tata tertib',
                      icon: Icons.shield_outlined,
                      color: const Color(0xFF1B3B6F),
                    ),
                    BkStatCard(
                      label: 'Pemantauan',
                      value: '${BkHelper.asInt(_recordStats['total_monitoring'])}',
                      unit: 'Siswa',
                      subtitle: 'Sedang dipantau',
                      icon: Icons.visibility_outlined,
                      color: AppColors.warning,
                    ),
                    BkStatCard(
                      label: 'Selesai',
                      value: '${BkHelper.asInt(_recordStats['total_completed'])}',
                      unit: 'Sesi',
                      subtitle: 'Layanan tuntas',
                      icon: Icons.check_circle_outline_rounded,
                      color: AppColors.success,
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                TextField(
                  controller: _recSearchCtrl,
                  onSubmitted: (_) => _fetchRecords(),
                  decoration: InputDecoration(
                    hintText: 'Cari siswa, kode layanan, atau permasalahan...',
                    hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _accentBlue),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18, color: _accentBlue),
                      onPressed: _fetchRecords,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _recCategory,
                        isDense: true,
                        isExpanded: true,
                        decoration: bkInputDecoration('Kategori'),
                        items: [
                          const DropdownMenuItem(value: 'all', child: Text('Semua Kategori')),
                          ..._recordCategories.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _recCategory = v);
                            _fetchRecords();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _recStatus,
                        isDense: true,
                        isExpanded: true,
                        decoration: bkInputDecoration('Status'),
                        items: [
                          const DropdownMenuItem(value: 'all', child: Text('Semua Status')),
                          ..._recordStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis))),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _recStatus = v);
                            _fetchRecords();
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (_records.isEmpty)
                  const BkEmptyState(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'Belum Ada Catatan Layanan Konseling',
                    subtitle: 'Tekan tombol Buat Catatan Konseling di kanan bawah untuk mencatat layanan konseling siswa.',
                    color: _accentBlue,
                  )
                else
                  ..._records.map((rec) {
                    final stColor = _recordStatusColor(rec['status']?.toString());
                    final isPrivate = (rec['confidentiality'] ?? '').toString().toLowerCase().contains('rahasia');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: () => _showRecordDetail(rec),
                        child: Padding(
                          padding: const EdgeInsets.all(13),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  BkBadge(label: BkHelper.cleanStr(rec['bap_number'], 'LK-BK'), color: _accentBlue),
                                  const SizedBox(width: 6),
                                  BkBadge(label: rec['status']?.toString() ?? '-', color: stColor),
                                  const Spacer(),
                                  Icon(
                                    isPrivate ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
                                    size: 14,
                                    color: isPrivate ? AppColors.danger : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    BkHelper.formatDateIndo(rec['date']?.toString()),
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  BkStudentAvatar(
                                    photo: rec['student_photo']?.toString(),
                                    name: rec['student_name']?.toString() ?? 'S',
                                    size: 38,
                                    accentColor: _accentBlue,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          rec['student_name']?.toString() ?? '-',
                                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                        ),
                                        Text(
                                          'Kelas ${rec['class_name'] ?? '-'} • ${rec['session_type'] ?? 'Individu'} • ${rec['category'] ?? '-'}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                rec['problem_summary']?.toString() ?? '-',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textPrimary, height: 1.4),
                              ),
                              const Divider(height: 16, color: AppColors.border),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton.icon(
                                    onPressed: () => _showRecordDetail(rec),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF059669),
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                                    label: const Text('PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => _openRecordForm(existing: rec),
                                    style: TextButton.styleFrom(
                                      foregroundColor: _accentBlue,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(Icons.edit_outlined, size: 15),
                                    label: const Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => _deleteRecord(rec),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.danger,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(Icons.delete_outline_rounded, size: 15),
                                    label: const Text('Hapus', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }

  Widget _buildVisitsTab() {
    return RefreshIndicator(
      onRefresh: _fetchVisits,
      child: _loadingVisits
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [
                BkKpiGrid2x2(
                  children: [
                    BkStatCard(
                      label: 'Total Kunjungan',
                      value: '${BkHelper.asInt(_visitStats['total_visits'], _visits.length)}',
                      unit: 'Visit',
                      subtitle: 'Home visit tercatat',
                      icon: Icons.home_work_outlined,
                      color: _accentEmerald,
                    ),
                    BkStatCard(
                      label: 'Direncanakan',
                      value: '${BkHelper.asInt(_visitStats['total_scheduled'])}',
                      unit: 'Agenda',
                      subtitle: 'Agenda kunjungan',
                      icon: Icons.event_note_rounded,
                      color: AppColors.warning,
                    ),
                    BkStatCard(
                      label: 'Terlaksana',
                      value: '${BkHelper.asInt(_visitStats['total_conducted'])}',
                      unit: 'Visit',
                      subtitle: 'Sudah dikunjungi',
                      icon: Icons.directions_walk_rounded,
                      color: _accentBlue,
                    ),
                    BkStatCard(
                      label: 'Tuntas / Selesai',
                      value: '${BkHelper.asInt(_visitStats['total_completed'])}',
                      unit: 'Kasus',
                      subtitle: 'Kasus selesai',
                      icon: Icons.verified_rounded,
                      color: AppColors.success,
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                TextField(
                  controller: _visitSearchCtrl,
                  onSubmitted: (_) => _fetchVisits(),
                  decoration: InputDecoration(
                    hintText: 'Cari siswa, orang tua, kode HV, atau tujuan...',
                    hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _accentEmerald),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18, color: _accentEmerald),
                      onPressed: _fetchVisits,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _visitCategory,
                        isDense: true,
                        isExpanded: true,
                        decoration: bkInputDecoration('Kategori'),
                        items: [
                          const DropdownMenuItem(value: 'all', child: Text('Semua Kategori')),
                          ..._visitCategories.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _visitCategory = v);
                            _fetchVisits();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _visitStatus,
                        isDense: true,
                        isExpanded: true,
                        decoration: bkInputDecoration('Status'),
                        items: [
                          const DropdownMenuItem(value: 'all', child: Text('Semua Status')),
                          ..._visitStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis))),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _visitStatus = v);
                            _fetchVisits();
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (_visits.isEmpty)
                  const BkEmptyState(
                    icon: Icons.home_outlined,
                    title: 'Belum Ada Catatan Kunjungan Rumah',
                    subtitle: 'Tekan tombol Catat Home Visit di kanan bawah untuk mendokumentasikan kunjungan rumah.',
                    color: _accentEmerald,
                  )
                else
                  ..._visits.map((v) {
                    final stColor = _visitStatusColor(v['status']?.toString());
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: () => _showVisitDetail(v),
                        child: Padding(
                          padding: const EdgeInsets.all(13),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  BkBadge(label: BkHelper.cleanStr(v['visit_code'], 'HV'), color: _accentEmerald),
                                  const SizedBox(width: 6),
                                  BkBadge(label: v['status']?.toString() ?? '-', color: stColor),
                                  const Spacer(),
                                  Text(
                                    BkHelper.formatDateIndo(v['visit_date']?.toString()),
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  BkStudentAvatar(
                                    photo: v['student_photo']?.toString(),
                                    name: v['student_name']?.toString() ?? 'S',
                                    size: 38,
                                    accentColor: _accentEmerald,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          v['student_name']?.toString() ?? '-',
                                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                        ),
                                        Text(
                                          'Kelas ${v['class_name'] ?? '-'} • ${v['category'] ?? '-'}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                v['visit_purpose']?.toString() ?? '-',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textPrimary, height: 1.4),
                              ),
                              if (BkHelper.cleanStr(v['parent_met']).isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Orang Tua Ditemui: ${v['parent_met']} • Petugas: ${BkHelper.cleanStr(v['officers'], '-')}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                ),
                              ],
                              const Divider(height: 16, color: AppColors.border),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton.icon(
                                    onPressed: () => _showVisitDetail(v),
                                    style: TextButton.styleFrom(
                                      foregroundColor: _accentEmerald,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                                    label: const Text('PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => _openVisitForm(existing: v),
                                    style: TextButton.styleFrom(
                                      foregroundColor: _accentBlue,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(Icons.edit_outlined, size: 15),
                                    label: const Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => _deleteVisit(v),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.danger,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(Icons.delete_outline_rounded, size: 15),
                                    label: const Text('Hapus', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
