import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/storage_service.dart';
import 'counseling_shared_widgets.dart';

/// Modul Bimbingan Karir & Pemetaan Minat Bakat (Guru BK) —
/// Terhubung penuh ke `/api/counseling/career` (CRUD + Filter + Cetak PDF).
class TeacherCounselingCareerScreen extends StatefulWidget {
  const TeacherCounselingCareerScreen({super.key});

  @override
  State<TeacherCounselingCareerScreen> createState() => _TeacherCounselingCareerScreenState();
}

class _TeacherCounselingCareerScreenState extends State<TeacherCounselingCareerScreen> {
  static const Color _accent = Color(0xFF1B3B6F);

  static const List<String> _pathways = [
    'Kuliah (PTN/PTS)',
    'Bekerja / Wirausaha',
    'Sekolah Kedinasan / TNI-Polri',
    'Belum Menentukan',
  ];

  static const List<String> _statusOptions = [
    'Pemetaan Awal',
    'Dalam Pendampingan',
    'Siap Lanjut',
    'Selesai',
  ];

  static const List<String> _parentSupports = [
    'Mendukung',
    'Perlu Diskusi',
    'Belum Sepakat',
  ];

  static const List<String> _interestPresets = [
    'Teknologi & IT',
    'Bisnis & Wirausaha',
    'Kesehatan & Medis',
    'Teknik & Rekayasa',
    'Seni & Desain',
    'Pendidikan & Sosial',
    'Hukum & Pemerintahan',
    'Olahraga & Kedinasan',
  ];

  static const List<String> _riasecPresets = [
    'Realistic (R)',
    'Investigative (I)',
    'Artistic (A)',
    'Social (S)',
    'Enterprising (E)',
    'Conventional (C)',
  ];

  bool _isLoading = true;
  BkAcademicYearInfo _ay = const BkAcademicYearInfo();
  Map<String, dynamic> _schoolProfile = {};
  String _teacherId = '';

  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _assignedClasses = [];
  List<BkStudentOption> _studentOptions = [];

  String _pathwayFilter = 'all';
  String _statusFilter = 'all';
  String _assessmentFilter = 'all';
  String _classFilter = 'all';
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
    final results = await Future.wait([
      BkHelper.fetchActiveAcademicYear(),
      BkHelper.fetchSchoolProfile(),
    ]);
    _ay = results[0] as BkAcademicYearInfo;
    _schoolProfile = results[1] as Map<String, dynamic>;
    await Future.wait([
      _fetchItems(),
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

  Future<void> _fetchItems() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingCareer(
          teacherId: _teacherId,
          academicYearId: _ay.id,
          pathway: _pathwayFilter,
          status: _statusFilter,
          assessment: _assessmentFilter,
          classId: _classFilter,
          search: _searchCtrl.text.trim(),
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _items = (decoded['items'] as List<dynamic>? ?? [])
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

  Color _pathwayColor(String? pathway) {
    final p = (pathway ?? '').toLowerCase();
    if (p.contains('kuliah')) return const Color(0xFF1B3B6F);
    if (p.contains('bekerja')) return const Color(0xFF059669);
    if (p.contains('kedinasan')) return const Color(0xFFD97706);
    return const Color(0xFF64748B);
  }

  Color _statusColor(String? status) {
    final s = (status ?? '').toLowerCase();
    if (s.contains('selesai') || s.contains('siap')) return AppColors.success;
    if (s.contains('awal')) return AppColors.warning;
    return _accent;
  }

  Future<void> _openFormDialog({Map<String, dynamic>? existing}) async {
    if (_studentOptions.isEmpty) await _loadStudentOptions();
    if (!mounted) return;

    final isEdit = existing != null;
    int? studentId = isEdit ? BkHelper.asInt(existing['student_id']) : null;
    String studentLabel = isEdit
        ? '${existing['student_name'] ?? '-'} (${existing['class_name'] ?? '-'})'
        : '';

    final dateCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['assessment_date'], BkHelper.todayIso()) : BkHelper.todayIso(),
    );
    final instCtrl = TextEditingController(text: isEdit ? (existing['target_institution']?.toString() ?? '') : '');
    final majorCtrl = TextEditingController(text: isEdit ? (existing['target_major_or_job']?.toString() ?? '') : '');
    final interestCtrl = TextEditingController(text: isEdit ? (existing['interests_talents']?.toString() ?? '') : '');
    final riasecCtrl = TextEditingController(text: isEdit ? (existing['riasec_or_psychotest']?.toString() ?? '') : '');
    final strengthCtrl = TextEditingController(text: isEdit ? (existing['academic_strengths']?.toString() ?? '') : '');
    final notesCtrl = TextEditingController(text: isEdit ? (existing['counseling_notes']?.toString() ?? '') : '');
    final planCtrl = TextEditingController(text: isEdit ? (existing['action_plan']?.toString() ?? '') : '');

    String pathway = isEdit && _pathways.contains(existing['career_pathway'])
        ? existing['career_pathway'].toString()
        : 'Kuliah (PTN/PTS)';
    String parentSupport = isEdit && _parentSupports.contains(existing['parent_support'])
        ? existing['parent_support'].toString()
        : 'Mendukung';
    String status = isEdit && _statusOptions.contains(existing['status'])
        ? existing['status'].toString()
        : 'Dalam Pendampingan';
    bool hasAssessment = isEdit ? (existing['has_assessment'] == true) : false;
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
                          color: _accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.explore_rounded, color: _accent, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isEdit ? 'Edit Pemetaan Karir' : 'Tambah Pemetaan Minat & Karir',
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
                              });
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
                                decoration: bkInputDecoration('Tanggal Pemetaan *'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: status,
                                isExpanded: true,
                                decoration: bkInputDecoration('Status'),
                                items: _statusOptions
                                    .map((s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => status = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        DropdownButtonFormField<String>(
                          initialValue: pathway,
                          isExpanded: true,
                          decoration: bkInputDecoration('Jalur Karir Utama *'),
                          items: _pathways
                              .map((p) => DropdownMenuItem(value: p, child: Text(p, overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => pathway = v);
                          },
                        ),
                        const SizedBox(height: 10),

                        TextField(
                          controller: instCtrl,
                          decoration: bkInputDecoration(
                            'Kampus / Perusahaan / Instansi Tujuan',
                            hint: 'Contoh: UGM / ITB / STAN / Wirausaha',
                          ),
                        ),
                        const SizedBox(height: 10),

                        TextField(
                          controller: majorCtrl,
                          decoration: bkInputDecoration(
                            'Program Studi / Profesi Impian',
                            hint: 'Contoh: Teknik Informatika / Perawat / Pengusaha',
                          ),
                        ),
                        const SizedBox(height: 12),

                        Text(
                          'Pilihan Cepat Minat & Bakat:',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _interestPresets.map((preset) {
                            return InkWell(
                              onTap: () {
                                final curr = interestCtrl.text.trim();
                                if (curr.isEmpty) {
                                  interestCtrl.text = preset;
                                } else if (!curr.toLowerCase().contains(preset.toLowerCase())) {
                                  interestCtrl.text = '$curr, $preset';
                                }
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _accent.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: _accent.withValues(alpha: 0.28)),
                                ),
                                child: Text(
                                  '+ $preset',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.w600, color: _accent),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 8),

                        TextField(
                          controller: interestCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Minat & Bakat Utama'),
                        ),
                        const SizedBox(height: 10),

                        // Asesmen / Psikotes / RIASEC
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _accent.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _accent.withValues(alpha: 0.22)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CheckboxListTile(
                                value: hasAssessment,
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: _accent,
                                title: Text(
                                  'Siswa telah mengikuti asesmen / psikotes / RIASEC',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                ),
                                onChanged: (v) => setModalState(() => hasAssessment = v == true),
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: _riasecPresets.map((r) {
                                  return InkWell(
                                    onTap: () => setModalState(() {
                                      hasAssessment = true;
                                      final curr = riasecCtrl.text.trim();
                                      riasecCtrl.text = curr.isEmpty ? r : '$curr, $r';
                                    }),
                                    borderRadius: BorderRadius.circular(7),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(color: _accent.withValues(alpha: 0.3)),
                                      ),
                                      child: Text(
                                        '+ $r',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.w700, color: _accent),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: riasecCtrl,
                                decoration: bkInputDecoration('Hasil Psikotes / Tipe RIASEC'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        DropdownButtonFormField<String>(
                          initialValue: parentSupport,
                          decoration: bkInputDecoration('Dukungan Orang Tua'),
                          items: _parentSupports.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => parentSupport = v);
                          },
                        ),
                        const SizedBox(height: 10),

                        TextField(
                          controller: strengthCtrl,
                          decoration: bkInputDecoration('Keunggulan Akademik / Prestasi'),
                        ),
                        const SizedBox(height: 10),

                        TextField(
                          controller: notesCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Catatan Konsultasi Guru BK'),
                        ),
                        const SizedBox(height: 10),

                        TextField(
                          controller: planCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Rencana Persiapan & Tindak Lanjut'),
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
                                  setModalState(() => saving = true);
                                  try {
                                    final payload = {
                                      'assessment_date': dateCtrl.text.trim(),
                                      'student_id': studentId,
                                      'counselor_id': int.tryParse(_teacherId),
                                      'academic_year_id': _ay.id,
                                      'career_pathway': pathway,
                                      'target_institution': instCtrl.text.trim(),
                                      'target_major_or_job': majorCtrl.text.trim(),
                                      'interests_talents': interestCtrl.text.trim(),
                                      'riasec_or_psychotest': riasecCtrl.text.trim(),
                                      'has_assessment': hasAssessment,
                                      'academic_strengths': strengthCtrl.text.trim(),
                                      'parent_support': parentSupport,
                                      'counseling_notes': notesCtrl.text.trim(),
                                      'action_plan': planCtrl.text.trim(),
                                      'status': status,
                                    };
                                    final res = isEdit
                                        ? await ApiService.put(
                                            ApiEndpoints.counselingCareerById(BkHelper.asInt(existing['id'])),
                                            payload,
                                          )
                                        : await ApiService.post(ApiEndpoints.counselingCareerSubmit, payload);

                                    if (res.statusCode >= 200 && res.statusCode < 300) {
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      if (mounted) {
                                        ScaffoldMessenger.of(this.context).showSnackBar(
                                          SnackBar(
                                            backgroundColor: AppColors.success,
                                            content: Text(
                                              isEdit ? 'Pemetaan karir diperbarui.' : 'Pemetaan minat bakat & karir disimpan.',
                                            ),
                                          ),
                                        );
                                      }
                                      _fetchItems();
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
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white, elevation: 0),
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

  void _showDetailDialog(Map<String, dynamic> item) {
    final pColor = _pathwayColor(item['career_pathway']?.toString());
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
                          BkHelper.cleanStr(item['career_code'], 'Pemetaan Karir'),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: _accent),
                        ),
                        Text(
                          '${item['student_name'] ?? '-'} • Kelas ${item['class_name'] ?? '-'}',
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
                  BkBadge(label: item['career_pathway']?.toString() ?? '-', color: pColor),
                  BkBadge(label: item['status']?.toString() ?? '-', color: _statusColor(item['status']?.toString())),
                  if (item['has_assessment'] == true)
                    const BkBadge(label: 'Sudah Asesmen', color: _accent, icon: Icons.check_circle_outline_rounded),
                ],
              ),
              const Divider(height: 20, color: AppColors.border),
              bkDetailRow('Tanggal Pemetaan', BkHelper.formatDateIndo(item['assessment_date']?.toString(), longMonth: true)),
              bkDetailRow('Instansi / Kampus', BkHelper.cleanStr(item['target_institution'], '-')),
              bkDetailRow('Prodi / Profesi', BkHelper.cleanStr(item['target_major_or_job'], '-')),
              bkDetailRow('Dukungan Ortu', BkHelper.cleanStr(item['parent_support'], '-')),
              const SizedBox(height: 10),
              _detailBox('Minat & Bakat Utama', BkHelper.cleanStr(item['interests_talents'], '-')),
              _detailBox('Hasil Asesmen / RIASEC', BkHelper.cleanStr(item['riasec_or_psychotest'], '-')),
              _detailBox('Keunggulan Akademik', BkHelper.cleanStr(item['academic_strengths'], '-')),
              _detailBox('Catatan Konsultasi BK', BkHelper.cleanStr(item['counseling_notes'], '-')),
              _detailBox('Rencana Tindak Lanjut', BkHelper.cleanStr(item['action_plan'], '-')),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final msg = await BkHelper.exportCareerGuidancePdf(item, _schoolProfile);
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
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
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

  Future<void> _deleteItem(Map<String, dynamic> item) async {
    final ok = await showBkConfirmDeleteDialog(
      context,
      title: 'Hapus Pemetaan Karir?',
      message: 'Hapus data pemetaan ${item['career_code'] ?? ''} atas nama ${item['student_name'] ?? '-'}?',
    );
    if (!ok) return;
    try {
      final res = await ApiService.delete(ApiEndpoints.counselingCareerById(BkHelper.asInt(item['id'])));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: AppColors.success, content: Text('Data pemetaan karir dihapus.')),
          );
        }
        _fetchItems();
      }
    } catch (_) {}
  }

  Widget _detailBox(String heading, String body) {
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
              'Bimbingan Karir / Minat Bakat',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
            ),
            Text(
              _ay.label,
              style: GoogleFonts.plusJakartaSans(fontSize: 11, color: Colors.white.withValues(alpha: 0.88)),
            ),
          ],
        ),
        actions: [
          IconButton(onPressed: _fetchItems, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openFormDialog(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text('Tambah Pemetaan', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5)),
      ),
      body: RefreshIndicator(
        onRefresh: _fetchItems,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                children: [
                  BkKpiGrid2x2(
                    children: [
                      BkStatCard(
                        label: 'Minat Kuliah',
                        value: '${BkHelper.asInt(_stats['total_kuliah'])}',
                        unit: 'Siswa',
                        subtitle: 'PTN / PTS',
                        icon: Icons.school_outlined,
                        color: const Color(0xFF1B3B6F),
                      ),
                      BkStatCard(
                        label: 'Bekerja / Usaha',
                        value: '${BkHelper.asInt(_stats['total_kerja'])}',
                        unit: 'Siswa',
                        subtitle: 'Kerja & wirausaha',
                        icon: Icons.work_outline_rounded,
                        color: const Color(0xFF059669),
                      ),
                      BkStatCard(
                        label: 'Kedinasan / TNI',
                        value: '${BkHelper.asInt(_stats['total_kedinasan'])}',
                        unit: 'Siswa',
                        subtitle: 'Kedinasan & Polri',
                        icon: Icons.explore_outlined,
                        color: const Color(0xFFD97706),
                      ),
                      BkStatCard(
                        label: 'Sudah Asesmen',
                        value: '${BkHelper.asInt(_stats['total_assessed'])}',
                        unit: '/ ${BkHelper.asInt(_stats['total_records'], _items.length)}',
                        subtitle: 'Siswa terasesmen',
                        icon: Icons.lightbulb_outline_rounded,
                        color: _accent,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Search Bar
                  TextField(
                    controller: _searchCtrl,
                    onSubmitted: (_) => _fetchItems(),
                    decoration: InputDecoration(
                      hintText: 'Cari siswa, minat bakat, kampus, atau profesi...',
                      hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                      prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _accent),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18, color: _accent),
                        onPressed: _fetchItems,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Pathway filter chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in const [
                          ('all', 'Semua Jalur'),
                          ('Kuliah (PTN/PTS)', 'Kuliah'),
                          ('Bekerja / Wirausaha', 'Bekerja / Usaha'),
                          ('Sekolah Kedinasan / TNI-Polri', 'Kedinasan'),
                          ('Belum Menentukan', 'Belum Menentukan'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(entry.$2),
                              selected: _pathwayFilter == entry.$1,
                              selectedColor: entry.$1 == 'all' ? _accent : _pathwayColor(entry.$1),
                              labelStyle: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: _pathwayFilter == entry.$1 ? Colors.white : AppColors.textPrimary,
                              ),
                              onSelected: (_) {
                                setState(() => _pathwayFilter = entry.$1);
                                _fetchItems();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),

                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _classFilter,
                          isDense: true,
                          isExpanded: true,
                          decoration: bkInputDecoration('Kelas'),
                          items: [
                            const DropdownMenuItem(value: 'all', child: Text('Semua Kelas')),
                            ..._assignedClasses.map(
                              (c) => DropdownMenuItem(
                                value: c['id']?.toString() ?? '',
                                child: Text('Kelas ${c['class_name'] ?? '-'}', overflow: TextOverflow.ellipsis),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _classFilter = v);
                              _fetchItems();
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _statusFilter,
                          isDense: true,
                          isExpanded: true,
                          decoration: bkInputDecoration('Status'),
                          items: [
                            const DropdownMenuItem(value: 'all', child: Text('Semua')),
                            ..._statusOptions.map(
                              (s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis)),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _statusFilter = v);
                              _fetchItems();
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _assessmentFilter,
                          isDense: true,
                          isExpanded: true,
                          decoration: bkInputDecoration('Asesmen'),
                          items: const [
                            DropdownMenuItem(value: 'all', child: Text('Semua')),
                            DropdownMenuItem(value: 'yes', child: Text('Sudah')),
                            DropdownMenuItem(value: 'no', child: Text('Belum')),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _assessmentFilter = v);
                              _fetchItems();
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (_items.isEmpty)
                    const BkEmptyState(
                      icon: Icons.explore_outlined,
                      title: 'Belum Ada Pemetaan Karir Siswa',
                      subtitle:
                          'Tekan tombol Tambah Pemetaan di kanan bawah untuk mencatat minat bakat, hasil asesmen/RIASEC, dan rencana studi/karir siswa.',
                      color: _accent,
                    )
                  else
                    ..._items.map((item) {
                      final pColor = _pathwayColor(item['career_pathway']?.toString());
                      final sColor = _statusColor(item['status']?.toString());
                      final targetInst = BkHelper.cleanStr(item['target_institution']);
                      final targetMajor = BkHelper.cleanStr(item['target_major_or_job']);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(15),
                          onTap: () => _showDetailDialog(item),
                          child: Padding(
                            padding: const EdgeInsets.all(13),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    BkBadge(label: item['career_pathway']?.toString() ?? '-', color: pColor),
                                    const SizedBox(width: 6),
                                    BkBadge(label: item['status']?.toString() ?? '-', color: sColor),
                                    const Spacer(),
                                    Text(
                                      BkHelper.formatDateIndo(item['assessment_date']?.toString()),
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    BkStudentAvatar(
                                      photo: item['student_photo']?.toString(),
                                      name: item['student_name']?.toString() ?? 'S',
                                      size: 38,
                                      accentColor: pColor,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item['student_name']?.toString() ?? '-',
                                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                          ),
                                          Text(
                                            'Kelas ${item['class_name'] ?? '-'} • ${BkHelper.cleanStr(item['career_code'], '-')}',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (item['has_assessment'] == true)
                                      const BkBadge(
                                        label: 'Asesmen',
                                        color: _accent,
                                        icon: Icons.check_circle_outline_rounded,
                                      ),
                                  ],
                                ),
                                if (targetInst.isNotEmpty || targetMajor.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(9),
                                    decoration: BoxDecoration(
                                      color: pColor.withValues(alpha: 0.06),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: pColor.withValues(alpha: 0.2)),
                                    ),
                                    child: Text(
                                      [
                                        if (targetInst.isNotEmpty) targetInst,
                                        if (targetMajor.isNotEmpty) targetMajor,
                                      ].join(' • '),
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                                if (BkHelper.cleanStr(item['interests_talents']).isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Minat & Bakat: ${item['interests_talents']}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                                  ),
                                ],
                                const Divider(height: 16, color: AppColors.border),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _showDetailDialog(item),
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
                                      onPressed: () => _openFormDialog(existing: item),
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
                                      onPressed: () => _deleteItem(item),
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
      ),
    );
  }
}
