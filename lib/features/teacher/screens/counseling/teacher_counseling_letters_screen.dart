import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/storage_service.dart';
import 'counseling_shared_widgets.dart';

class TeacherCounselingLettersScreen extends StatefulWidget {
  const TeacherCounselingLettersScreen({super.key});

  @override
  State<TeacherCounselingLettersScreen> createState() => _TeacherCounselingLettersScreenState();
}

class _TeacherCounselingLettersScreenState extends State<TeacherCounselingLettersScreen> {
  static const Color _accent = Color(0xFF1B3B6F);
  static const List<String> _warningLevels = ['SP 1', 'SP 2', 'SP 3'];
  static const List<String> _letterStatuses = ['Draft', 'Diterbitkan', 'Diserahkan', 'Selesai'];

  bool _isLoading = true;
  BkAcademicYearInfo _ay = const BkAcademicYearInfo();
  Map<String, dynamic> _schoolProfile = {};
  String _teacherId = '';
  String _teacherName = 'Guru BK';

  List<Map<String, dynamic>> _letters = [];
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _assignedClasses = [];
  List<BkStudentOption> _studentOptions = [];

  String _tabType = 'all'; // 'all', 'warning', 'parent_call', 'home_visit'
  String _selectedClassId = 'all';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initAll();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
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
      _fetchLetters(),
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

  Future<void> _fetchLetters() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingLetters(
          teacherId: _teacherId,
          academicYearId: _ay.id,
          letterType: _tabType,
          classId: _selectedClassId,
          search: _searchCtrl.text.trim(),
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _letters = (decoded['letters'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            _stats = decoded['stats'] is Map<String, dynamic>
                ? Map<String, dynamic>.from(decoded['stats'])
                : {};
            _assignedClasses = (decoded['assigned_classes'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
          });
        }
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  (String, Color, IconData) _letterTypeMeta(String? type, String? warningLevel) {
    switch ((type ?? 'warning').toLowerCase()) {
      case 'parent_call':
        return ('Pemanggilan Ortu', const Color(0xFFD97706), Icons.groups_rounded);
      case 'home_visit':
        return ('Surat Home Visit', const Color(0xFF059669), Icons.home_work_outlined);
      default:
        return ('Surat Peringatan (${warningLevel ?? 'SP 1'})', _accent, Icons.warning_amber_rounded);
    }
  }

  Future<void> _chooseLetterTypeToCreate() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pilih Jenis Surat BK',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15.5),
              ),
              const SizedBox(height: 4),
              Text(
                'Pilih jenis surat resmi yang ingin diterbitkan:',
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              _letterTypeChoiceTile(
                ctx,
                type: 'warning',
                title: 'Surat Peringatan (SP 1 / SP 2 / SP 3)',
                subtitle: 'Peringatan tertulis resmi atas pelanggaran tata tertib siswa',
                icon: Icons.warning_amber_rounded,
                color: _accent,
              ),
              const SizedBox(height: 8),
              _letterTypeChoiceTile(
                ctx,
                type: 'parent_call',
                title: 'Surat Pemanggilan Orang Tua / Wali',
                subtitle: 'Undangan musyawarah pembinaan ke Ruang BK bersama wali kelas',
                icon: Icons.groups_rounded,
                color: const Color(0xFFD97706),
              ),
              const SizedBox(height: 8),
              _letterTypeChoiceTile(
                ctx,
                type: 'home_visit',
                title: 'Surat Pemberitahuan Kunjungan Rumah',
                subtitle: 'Surat tugas & pemberitahuan agenda Home Visit ke rumah siswa',
                icon: Icons.home_work_outlined,
                color: const Color(0xFF059669),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      await _openLetterForm(initialType: picked);
    }
  }

  Widget _letterTypeChoiceTile(
    BuildContext ctx, {
    required String type,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return InkWell(
      onTap: () => Navigator.pop(ctx, type),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: color),
          ],
        ),
      ),
    );
  }

  Future<void> _openLetterForm({
    String initialType = 'warning',
    Map<String, dynamic>? existing,
  }) async {
    if (_studentOptions.isEmpty) await _loadStudentOptions();
    if (!mounted) return;

    final isEdit = existing != null;
    String letterType = isEdit ? BkHelper.cleanStr(existing['letter_type'], 'warning') : initialType;
    int? studentId = isEdit ? BkHelper.asInt(existing['student_id']) : null;
    String studentLabel = isEdit
        ? '${existing['student_name'] ?? '-'} (${existing['class_name'] ?? '-'})'
        : '';

    String defaultPlan(String t) {
      if (t == 'parent_call') {
        return 'Menghadap Guru BK dan Wali Kelas untuk musyawarah penanganan perilaku serta penyusunan komitmen bersama.';
      }
      if (t == 'home_visit') {
        return 'Melakukan konfirmasi kondisi keluarga, memantau kendala belajar siswa, dan menyusun komitmen bersama orang tua siswa.';
      }
      return 'Siswa dan Orang Tua/Wali diwajibkan menghadap Guru BK untuk menandatangani surat perjanjian dan menerima pembinaan lanjutan.';
    }

    String defaultOfficers(String t) {
      if (t == 'parent_call') return 'Ruang Bimbingan Konseling (BK)';
      if (t == 'home_visit') return '$_teacherName (Guru BK) & Wali Kelas';
      return '$_teacherName (Guru BK)';
    }

    final numberCtrl = TextEditingController(text: isEdit ? (existing['letter_number']?.toString() ?? '') : '');
    final dateCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['date'], BkHelper.todayIso()) : BkHelper.todayIso(),
    );
    final visitDateCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['visit_date'], BkHelper.todayIso()) : BkHelper.todayIso(),
    );
    final visitTimeCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['visit_time'], '08:30 WIB') : '08:30 WIB',
    );
    final officersCtrl = TextEditingController(
      text: isEdit ? (existing['officers']?.toString() ?? '') : defaultOfficers(letterType),
    );
    final parentNameCtrl = TextEditingController(text: isEdit ? (existing['parent_name']?.toString() ?? '') : '');
    final parentPhoneCtrl = TextEditingController(text: isEdit ? (existing['parent_phone']?.toString() ?? '') : '');
    final parentAddrCtrl = TextEditingController(text: isEdit ? (existing['parent_address']?.toString() ?? '') : '');
    final reasonsCtrl = TextEditingController(text: isEdit ? (existing['reasons']?.toString() ?? '') : '');
    final planCtrl = TextEditingController(
      text: isEdit ? (existing['action_plan']?.toString() ?? '') : defaultPlan(letterType),
    );
    final notesCtrl = TextEditingController(text: isEdit ? (existing['notes']?.toString() ?? '') : '');

    String warningLevel = isEdit && _warningLevels.contains(existing['warning_level'])
        ? existing['warning_level'].toString()
        : 'SP 1';
    String status = isEdit && _letterStatuses.contains(existing['status'])
        ? existing['status'].toString()
        : 'Diterbitkan';

    List<Map<String, dynamic>> studentViolations = [];
    Set<int> selectedViolationIds = {};
    if (isEdit && existing['included_violation_ids'] != null) {
      try {
        final raw = existing['included_violation_ids'];
        final decoded = raw is String ? jsonDecode(raw) : raw;
        if (decoded is List) {
          selectedViolationIds = decoded.map((e) => BkHelper.asInt(e)).where((e) => e > 0).toSet();
        }
      } catch (_) {}
    }

    bool loadingViols = false;
    bool saving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final (_, typeColor, typeIcon) = _letterTypeMeta(letterType, warningLevel);
          return Dialog(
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
                            color: typeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(typeIcon, color: typeColor, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isEdit ? 'Edit Surat Resmi BK' : 'Terbitkan Surat Resmi BK',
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
                          // Jenis Surat
                          DropdownButtonFormField<String>(
                            initialValue: letterType,
                            decoration: bkInputDecoration('Jenis Surat *'),
                            items: const [
                              DropdownMenuItem(value: 'warning', child: Text('Surat Peringatan (SP)')),
                              DropdownMenuItem(value: 'parent_call', child: Text('Surat Pemanggilan Orang Tua')),
                              DropdownMenuItem(value: 'home_visit', child: Text('Surat Kunjungan Rumah')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() {
                                  letterType = v;
                                  if (!isEdit) {
                                    planCtrl.text = defaultPlan(v);
                                    officersCtrl.text = defaultOfficers(v);
                                  }
                                });
                              }
                            },
                          ),
                          const SizedBox(height: 10),

                          if (letterType == 'warning') ...[
                            DropdownButtonFormField<String>(
                              initialValue: warningLevel,
                              decoration: bkInputDecoration('Tingkat Surat Peringatan *'),
                              items: _warningLevels.map((l) => DropdownMenuItem(value: l, child: Text(l))).toList(),
                              onChanged: (v) {
                                if (v != null) setModalState(() => warningLevel = v);
                              },
                            ),
                            const SizedBox(height: 10),
                          ],

                          // Pilih Siswa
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
                                  parentNameCtrl.text = picked.parentName;
                                  parentPhoneCtrl.text = picked.parentPhone;
                                  parentAddrCtrl.text = picked.parentAddress;
                                  loadingViols = true;
                                });
                                final sum = await BkHelper.fetchStudentSummary(picked.id);
                                if (context.mounted) {
                                  final st = sum?['student'] as Map<String, dynamic>?;
                                  final viols = (sum?['violations'] as List<dynamic>? ?? [])
                                      .whereType<Map<String, dynamic>>()
                                      .toList();
                                  setModalState(() {
                                    studentViolations = viols;
                                    selectedViolationIds = viols
                                        .map((e) => BkHelper.asInt(e['id']))
                                        .where((e) => e > 0)
                                        .toSet();
                                    if (st != null) {
                                      final pName = BkHelper.cleanStr(st['parent_name']);
                                      final pPhone = BkHelper.cleanStr(st['parent_phone']);
                                      final pAddr = BkHelper.cleanStr(st['parent_address']);
                                      if (pName.isNotEmpty) parentNameCtrl.text = pName;
                                      if (pPhone.isNotEmpty) parentPhoneCtrl.text = pPhone;
                                      if (pAddr.isNotEmpty) parentAddrCtrl.text = pAddr;
                                    }
                                    loadingViols = false;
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
                                color: const Color(0xFFFFF1F2),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFFECDD3)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Lampirkan Catatan Pelanggaran (${selectedViolationIds.length}/${studentViolations.length}):',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: const Color(0xFF9F1239),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  ...studentViolations.map((v) {
                                    final vid = BkHelper.asInt(v['id']);
                                    final checked = selectedViolationIds.contains(vid);
                                    return CheckboxListTile(
                                      value: checked,
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      controlAffinity: ListTileControlAffinity.leading,
                                      activeColor: _accent,
                                      title: Text(
                                        '${BkHelper.formatDateIndo(v['date']?.toString())} • ${v['title'] ?? '-'}',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600),
                                      ),
                                      onChanged: (val) {
                                        setModalState(() {
                                          if (val == true) {
                                            selectedViolationIds.add(vid);
                                          } else {
                                            selectedViolationIds.remove(vid);
                                          }
                                        });
                                      },
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ],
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
                                  decoration: bkInputDecoration('Tanggal Surat *'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: status,
                                  isExpanded: true,
                                  decoration: bkInputDecoration('Status'),
                                  items: _letterStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                                  onChanged: (v) {
                                    if (v != null) setModalState(() => status = v);
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          TextField(
                            controller: numberCtrl,
                            decoration: bkInputDecoration('Nomor Surat (Opsional)', hint: 'Otomatis jika dikosongkan'),
                          ),
                          const SizedBox(height: 10),

                          if (letterType == 'parent_call' || letterType == 'home_visit') ...[
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: visitDateCtrl,
                                    readOnly: true,
                                    onTap: () async {
                                      final init = DateTime.tryParse(visitDateCtrl.text) ?? DateTime.now();
                                      final p = await showDatePicker(
                                        context: context,
                                        initialDate: init,
                                        firstDate: DateTime(2020),
                                        lastDate: DateTime(2035),
                                      );
                                      if (p != null) {
                                        setModalState(() {
                                          visitDateCtrl.text =
                                              '${p.year.toString().padLeft(4, '0')}-${p.month.toString().padLeft(2, '0')}-${p.day.toString().padLeft(2, '0')}';
                                        });
                                      }
                                    },
                                    decoration: bkInputDecoration(
                                      letterType == 'parent_call' ? 'Tanggal Pemanggilan' : 'Tanggal Kunjungan',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(controller: visitTimeCtrl, decoration: bkInputDecoration('Jam / Waktu')),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],

                          TextField(
                            controller: officersCtrl,
                            decoration: bkInputDecoration(
                              letterType == 'parent_call' ? 'Tempat Pertemuan' : 'Petugas / Guru BK',
                            ),
                          ),
                          const SizedBox(height: 10),

                          TextField(controller: parentNameCtrl, decoration: bkInputDecoration('Nama Orang Tua / Wali')),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(controller: parentPhoneCtrl, decoration: bkInputDecoration('No. HP Ortu')),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(controller: parentAddrCtrl, maxLines: 2, decoration: bkInputDecoration('Alamat Orang Tua')),
                          const SizedBox(height: 10),
                          TextField(
                            controller: reasonsCtrl,
                            maxLines: 3,
                            decoration: bkInputDecoration('Alasan / Latar Belakang Surat *'),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: planCtrl,
                            maxLines: 2,
                            decoration: bkInputDecoration('Rencana Tindak Lanjut / Pembinaan'),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: notesCtrl,
                            maxLines: 2,
                            decoration: bkInputDecoration('Catatan Tambahan (Opsional)'),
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
                                    if (reasonsCtrl.text.trim().isEmpty) {
                                      ScaffoldMessenger.of(this.context).showSnackBar(
                                        const SnackBar(content: Text('Alasan / latar belakang surat wajib diisi.')),
                                      );
                                      return;
                                    }
                                    setModalState(() => saving = true);
                                    try {
                                      final payload = {
                                        'letter_type': letterType,
                                        'letter_number': numberCtrl.text.trim(),
                                        'date': dateCtrl.text.trim(),
                                        'student_id': studentId,
                                        'counselor_id': int.tryParse(_teacherId),
                                        'academic_year_id': _ay.id,
                                        'warning_level': warningLevel,
                                        'reasons': reasonsCtrl.text.trim(),
                                        'action_plan': planCtrl.text.trim(),
                                        'visit_date': (letterType == 'parent_call' || letterType == 'home_visit')
                                            ? visitDateCtrl.text.trim()
                                            : null,
                                        'visit_time': visitTimeCtrl.text.trim(),
                                        'officers': officersCtrl.text.trim(),
                                        'parent_name': parentNameCtrl.text.trim(),
                                        'parent_phone': parentPhoneCtrl.text.trim(),
                                        'parent_address': parentAddrCtrl.text.trim(),
                                        'included_violation_ids': jsonEncode(selectedViolationIds.toList()),
                                        'status': status,
                                        'notes': notesCtrl.text.trim(),
                                      };
                                      final res = isEdit
                                          ? await ApiService.put(
                                              ApiEndpoints.counselingLetterById(BkHelper.asInt(existing['id'])),
                                              payload,
                                            )
                                          : await ApiService.post(ApiEndpoints.counselingLettersSubmit, payload);

                                      if (res.statusCode >= 200 && res.statusCode < 300) {
                                        if (ctx.mounted) Navigator.pop(ctx);
                                        if (mounted) {
                                          ScaffoldMessenger.of(this.context).showSnackBar(
                                            SnackBar(
                                              backgroundColor: AppColors.success,
                                              content: Text(isEdit ? 'Surat BK diperbarui.' : 'Surat resmi BK berhasil diterbitkan.'),
                                            ),
                                          );
                                        }
                                        _fetchLetters();
                                      } else {
                                        final body = jsonDecode(res.body);
                                        if (mounted) {
                                          ScaffoldMessenger.of(this.context).showSnackBar(
                                            SnackBar(
                                              backgroundColor: AppColors.danger,
                                              content: Text(body['error']?.toString() ?? 'Gagal menyimpan surat.'),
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
                            style: ElevatedButton.styleFrom(backgroundColor: typeColor, foregroundColor: Colors.white, elevation: 0),
                            icon: saving
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.save_rounded, size: 17),
                            label: Text(isEdit ? 'Perbarui' : 'Terbitkan', style: const TextStyle(fontWeight: FontWeight.bold)),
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

  Future<void> _openLetterDetail(Map<String, dynamic> summaryLetter) async {
    Map<String, dynamic> fullLetter = summaryLetter;
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingLetterById(BkHelper.asInt(summaryLetter['id'])),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['letter'] is Map<String, dynamic>) {
          fullLetter = Map<String, dynamic>.from(decoded['letter']);
        }
      }
    } catch (_) {}

    if (!mounted) return;
    final (typeLabel, typeColor, _) = _letterTypeMeta(
      fullLetter['letter_type']?.toString(),
      fullLetter['warning_level']?.toString(),
    );
    final violations = (fullLetter['violations'] is List) ? (fullLetter['violations'] as List) : [];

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
                          BkHelper.cleanStr(fullLetter['letter_number'], 'Surat BK'),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: typeColor),
                        ),
                        Text(
                          '${fullLetter['student_name'] ?? '-'} • Kelas ${fullLetter['class_name'] ?? '-'}',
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
                  BkBadge(label: typeLabel, color: typeColor),
                  BkBadge(label: fullLetter['status']?.toString() ?? 'Diterbitkan', color: const Color(0xFF1B3B6F)),
                ],
              ),
              const Divider(height: 20, color: AppColors.border),
              bkDetailRow('Tanggal Surat', BkHelper.formatDateIndo(fullLetter['date']?.toString(), longMonth: true)),
              bkDetailRow('Orang Tua / Wali', BkHelper.cleanStr(fullLetter['parent_name'], '-')),
              bkDetailRow('No. HP Ortu', BkHelper.cleanStr(fullLetter['parent_phone'], '-')),
              bkDetailRow('Alamat Ortu', BkHelper.cleanStr(fullLetter['parent_address'], '-')),
              if (fullLetter['letter_type'] == 'parent_call' || fullLetter['letter_type'] == 'home_visit') ...[
                bkDetailRow('Jadwal', '${BkHelper.formatDateIndo(fullLetter['visit_date']?.toString(), longMonth: true)} • ${fullLetter['visit_time'] ?? '-'}'),
                bkDetailRow(
                  fullLetter['letter_type'] == 'parent_call' ? 'Tempat' : 'Petugas',
                  BkHelper.cleanStr(fullLetter['officers'], '-'),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Alasan / Latar Belakang', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                    const SizedBox(height: 3),
                    Text(BkHelper.cleanStr(fullLetter['reasons'], '-'), style: GoogleFonts.plusJakartaSans(fontSize: 12, height: 1.4)),
                  ],
                ),
              ),
              if (BkHelper.cleanStr(fullLetter['action_plan']).isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Rencana Pembinaan / Tindak Lanjut', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                      const SizedBox(height: 3),
                      Text(BkHelper.cleanStr(fullLetter['action_plan'], '-'), style: GoogleFonts.plusJakartaSans(fontSize: 12, height: 1.4)),
                    ],
                  ),
                ),
              ],
              if (violations.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Pelanggaran Terlampir (${violations.length}):',
                  style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: _accent),
                ),
                const SizedBox(height: 4),
                ...violations.map((v) {
                  final vm = v is Map ? v : {};
                  return Text(
                    '• ${BkHelper.formatDateIndo(vm['date']?.toString())} — ${vm['title'] ?? '-'}',
                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textPrimary),
                  );
                }),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final msg = await BkHelper.exportCounselingLetterPdf(fullLetter, _schoolProfile);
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
                      label: const Text('Cetak / PDF', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: typeColor, foregroundColor: Colors.white),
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

  Future<void> _deleteLetter(Map<String, dynamic> letter) async {
    final ok = await showBkConfirmDeleteDialog(
      context,
      title: 'Hapus Surat Ini?',
      message: 'Surat nomor ${letter['letter_number'] ?? '-'} akan dihapus secara permanen.',
    );
    if (!ok) return;
    try {
      final res = await ApiService.delete(ApiEndpoints.counselingLetterById(BkHelper.asInt(letter['id'])));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: AppColors.success, content: Text('Surat berhasil dihapus.')),
          );
        }
        _fetchLetters();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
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
              'Kelola Surat BK',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16.5, color: Colors.white),
            ),
            Text(
              _ay.label,
              style: GoogleFonts.plusJakartaSans(fontSize: 11, color: Colors.white.withValues(alpha: 0.88)),
            ),
          ],
        ),
        actions: [
          IconButton(onPressed: _fetchLetters, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _chooseLetterTypeToCreate,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text('Buat Surat', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5)),
      ),
      body: RefreshIndicator(
        onRefresh: _fetchLetters,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                children: [
                  BkKpiGrid2x2(
                    children: [
                      BkStatCard(
                        label: 'Total Surat',
                        value: '${BkHelper.asInt(_stats['total_letters'], _letters.length)}',
                        unit: 'Surat',
                        subtitle: '${BkHelper.asInt(_stats['total_published'])} diterbitkan',
                        icon: Icons.mail_outline_rounded,
                        color: const Color(0xFF475569),
                      ),
                      BkStatCard(
                        label: 'Surat Peringatan',
                        value: '${BkHelper.asInt(_stats['total_warning'])}',
                        unit: 'SP',
                        subtitle: 'SP1:${BkHelper.asInt(_stats['total_sp1'])} SP2:${BkHelper.asInt(_stats['total_sp2'])} SP3:${BkHelper.asInt(_stats['total_sp3'])}',
                        icon: Icons.warning_amber_rounded,
                        color: _accent,
                      ),
                      BkStatCard(
                        label: 'Pemanggilan Ortu',
                        value: '${BkHelper.asInt(_stats['total_parent_call'])}',
                        unit: 'Surat',
                        subtitle: 'Undangan wali murid',
                        icon: Icons.groups_rounded,
                        color: const Color(0xFFD97706),
                      ),
                      BkStatCard(
                        label: 'Home Visit',
                        value: '${BkHelper.asInt(_stats['total_home_visit'])}',
                        unit: 'Surat',
                        subtitle: 'Surat kunjungan rumah',
                        icon: Icons.home_work_outlined,
                        color: const Color(0xFF059669),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Filter Type Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in const [
                          ('all', 'Semua Surat'),
                          ('warning', 'Surat Peringatan'),
                          ('parent_call', 'Pemanggilan Ortu'),
                          ('home_visit', 'Home Visit'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(entry.$2),
                              selected: _tabType == entry.$1,
                              selectedColor: _accent,
                              labelStyle: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: _tabType == entry.$1 ? Colors.white : AppColors.textPrimary,
                              ),
                              onSelected: (_) {
                                setState(() => _tabType = entry.$1);
                                _fetchLetters();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _searchCtrl,
                          onSubmitted: (_) => _fetchLetters(),
                          decoration: InputDecoration(
                            hintText: 'Cari nomor surat / siswa...',
                            hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted),
                            prefixIcon: const Icon(Icons.search_rounded, size: 19, color: _accent),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedClassId,
                          isDense: true,
                          isExpanded: true,
                          decoration: bkInputDecoration('Kelas'),
                          items: [
                            const DropdownMenuItem(value: 'all', child: Text('Semua')),
                            ..._assignedClasses.map(
                              (c) => DropdownMenuItem(
                                value: c['id']?.toString() ?? '',
                                child: Text('${c['class_name'] ?? '-'}', overflow: TextOverflow.ellipsis),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _selectedClassId = v);
                              _fetchLetters();
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (_letters.isEmpty)
                    const BkEmptyState(
                      icon: Icons.mark_email_unread_outlined,
                      title: 'Belum Ada Surat BK Diterbitkan',
                      subtitle: 'Tekan tombol Buat Surat di kanan bawah untuk menerbitkan Surat Peringatan (SP 1–3), Pemanggilan Orang Tua, atau Surat Kunjungan Rumah.',
                      color: _accent,
                    )
                  else
                    ..._letters.map((l) {
                      final (typeLabel, typeColor, _) = _letterTypeMeta(
                        l['letter_type']?.toString(),
                        l['warning_level']?.toString(),
                      );
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(15),
                          onTap: () => _openLetterDetail(l),
                          child: Padding(
                            padding: const EdgeInsets.all(13),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    BkBadge(label: typeLabel, color: typeColor),
                                    const SizedBox(width: 6),
                                    BkBadge(
                                      label: l['status']?.toString() ?? 'Diterbitkan',
                                      color: const Color(0xFF1B3B6F),
                                    ),
                                    const Spacer(),
                                    Text(
                                      BkHelper.formatDateIndo(l['date']?.toString()),
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  BkHelper.cleanStr(l['letter_number'], '-'),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: typeColor,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    BkStudentAvatar(
                                      photo: l['student_photo']?.toString(),
                                      name: l['student_name']?.toString() ?? 'S',
                                      size: 36,
                                      accentColor: typeColor,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            l['student_name']?.toString() ?? '-',
                                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                          ),
                                          Text(
                                            'Kelas ${l['class_name'] ?? '-'} • Ortu: ${BkHelper.cleanStr(l['parent_name'], '-')}',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  BkHelper.cleanStr(l['reasons'], '-'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textPrimary, height: 1.4),
                                ),
                                const Divider(height: 16, color: AppColors.border),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _openLetterDetail(l),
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
                                      onPressed: () => _openLetterForm(existing: l),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(0xFF1B3B6F),
                                        padding: const EdgeInsets.symmetric(horizontal: 8),
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      icon: const Icon(Icons.edit_outlined, size: 15),
                                      label: const Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _deleteLetter(l),
                                      style: TextButton.styleFrom(
                                        foregroundColor: _accent,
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
      ),
    );
  }
}
