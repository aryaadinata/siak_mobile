import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/storage_service.dart';
import 'counseling_shared_widgets.dart';

class TeacherCounselingDisciplineScreen extends StatefulWidget {
  final int initialTab; // 0 = Input Pelanggaran, 1 = Laporan Guru
  const TeacherCounselingDisciplineScreen({super.key, this.initialTab = 0});

  @override
  State<TeacherCounselingDisciplineScreen> createState() => _TeacherCounselingDisciplineScreenState();
}

class _TeacherCounselingDisciplineScreenState extends State<TeacherCounselingDisciplineScreen>
    with SingleTickerProviderStateMixin {
  static const Color _accentRose = Color(0xFFE11D48);
  static const Color _accentIndigo = Color(0xFF1B3B6F);

  static const List<Map<String, String>> _commonViolations = [
    {'title': 'Terlambat Masuk Sekolah', 'level': 'ringan'},
    {'title': 'Atribut Seragam Tidak Lengkap', 'level': 'ringan'},
    {'title': 'Meninggalkan Kelas Tanpa Izin', 'level': 'sedang'},
    {'title': 'Membolos Jam Pelajaran', 'level': 'sedang'},
    {'title': 'Menggunakan HP Saat Jam Belajar', 'level': 'sedang'},
    {'title': 'Merokok / Vape di Lingkungan Sekolah', 'level': 'berat'},
    {'title': 'Perkelahian Antar Siswa', 'level': 'berat'},
    {'title': 'Tindakan Perundungan (Bullying)', 'level': 'berat'},
    {'title': 'Membawa Barang Terlarang', 'level': 'berat'},
  ];

  late TabController _tabController;
  BkAcademicYearInfo _ay = const BkAcademicYearInfo();
  String _teacherId = '';
  List<BkStudentOption> _studentOptions = [];

  // Tab 1: Pelanggaran BK
  bool _loadingViolations = true;
  List<Map<String, dynamic>> _violations = [];
  Map<String, dynamic> _violationStats = {};
  String _violationMode = 'severity';
  bool get _isPointsMode => _violationMode == 'points';
  List<Map<String, dynamic>> _violationTypes = [];
  List<Map<String, dynamic>> _pointsRecap = [];
  String _severityFilter = 'all';
  String _violationStatusFilter = 'all';
  String _violationClassFilter = 'all';
  final TextEditingController _violationSearchCtrl = TextEditingController();

  // Tab 2: Laporan Guru (Wali Kelas)
  bool _loadingReports = true;
  List<Map<String, dynamic>> _reports = [];
  Map<String, dynamic> _reportStats = {};
  List<Map<String, dynamic>> _assignedClasses = [];
  String _reportClassFilter = 'all';
  String _reportStatusFilter = 'all';
  final TextEditingController _reportSearchCtrl = TextEditingController();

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
    _violationSearchCtrl.dispose();
    _reportSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAll() async {
    final user = await StorageService.getUser();
    _teacherId = user?['id']?.toString() ?? '';
    _ay = await BkHelper.fetchActiveAcademicYear();
    await Future.wait([
      _fetchViolations(),
      _fetchReports(),
      _loadStudentOptions(),
      _fetchViolationTypes(),
      _fetchPointsRecap(),
    ]);
  }

  Future<void> _fetchViolationTypes() async {
    try {
      final res = await ApiService.get(ApiEndpoints.counselingViolationTypes);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _violationTypes = (decoded['violation_types'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchPointsRecap() async {
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingPointsRecap(academicYearId: _ay.id),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _pointsRecap = (decoded['recap'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            if (decoded['violation_mode'] == 'points' || decoded['violation_mode'] == 'severity') {
              _violationMode = decoded['violation_mode'].toString();
            }
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _loadStudentOptions() async {
    final opts = await BkHelper.fetchStudentOptions(
      teacherId: _teacherId,
      academicYearId: _ay.id,
    );
    if (mounted) setState(() => _studentOptions = opts);
  }

  Future<void> _fetchViolations() async {
    if (mounted) setState(() => _loadingViolations = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingViolations(academicYearId: _ay.id),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _violations = (decoded['violations'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            _violationStats = decoded['stats'] is Map<String, dynamic>
                ? Map<String, dynamic>.from(decoded['stats'])
                : {};
            if (decoded['violation_mode'] == 'points' || decoded['violation_mode'] == 'severity') {
              _violationMode = decoded['violation_mode'].toString();
            }
          });
        }
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loadingViolations = false);
    }
  }

  Future<void> _fetchReports() async {
    if (mounted) setState(() => _loadingReports = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingTeacherReports(
          teacherId: _teacherId,
          academicYearId: _ay.id,
          classId: _reportClassFilter,
          status: _reportStatusFilter,
          search: _reportSearchCtrl.text.trim(),
        ),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() {
            _reports = (decoded['reports'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            _reportStats = decoded['stats'] is Map<String, dynamic>
                ? Map<String, dynamic>.from(decoded['stats'])
                : {};
            _assignedClasses = (decoded['assigned_classes'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
          });
        }
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loadingReports = false);
    }
  }

  List<String> get _violationClasses {
    final set = <String>{};
    for (final v in _violations) {
      final c = BkHelper.cleanStr(v['class_name']);
      if (c.isNotEmpty) set.add(c);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<Map<String, dynamic>> get _filteredViolations {
    final q = _violationSearchCtrl.text.trim().toLowerCase();
    return _violations.where((v) {
      if (_severityFilter != 'all' &&
          (v['severity_level'] ?? '').toString().toLowerCase() != _severityFilter) {
        return false;
      }
      if (_violationStatusFilter != 'all' &&
          (v['status'] ?? '').toString().toLowerCase() != _violationStatusFilter.toLowerCase()) {
        return false;
      }
      if (_violationClassFilter != 'all' && (v['class_name'] ?? '').toString() != _violationClassFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final haystack = [
          v['student_name'],
          v['student_nis'],
          v['title'],
          v['description'],
          v['action_taken'],
        ].map((e) => (e ?? '').toString().toLowerCase()).join(' ');
        if (!haystack.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  Color _severityColor(String? level) {
    switch ((level ?? '').toLowerCase()) {
      case 'berat':
        return _accentRose;
      case 'sedang':
        return AppColors.warning;
      default:
        return AppColors.success;
    }
  }

  String _severityLabel(String? level) {
    switch ((level ?? '').toLowerCase()) {
      case 'berat':
        return 'Berat';
      case 'sedang':
        return 'Sedang';
      default:
        return 'Ringan';
    }
  }

  Color _violationStatusColor(String? status) {
    switch ((status ?? '').toLowerCase()) {
      case 'selesai':
        return AppColors.success;
      case 'pemantauan':
        return const Color(0xFF1B3B6F);
      default:
        return AppColors.warning;
    }
  }

  (String, Color) _reportStatusMeta(String? status) {
    switch ((status ?? '').trim()) {
      case 'Selesai':
        return ('Selesai', AppColors.success);
      case 'Dalam Proses Bimbingan':
      case 'Proses':
        return ('Dalam Bimbingan', const Color(0xFF1B3B6F));
      case 'Perlu Konseling Lanjutan':
        return ('Konseling Lanjutan', const Color(0xFF1B3B6F));
      default:
        return ('Menunggu Tindak Lanjut', AppColors.warning);
    }
  }

  Future<void> _openViolationForm({Map<String, dynamic>? existing}) async {
    if (_studentOptions.isEmpty) {
      await _loadStudentOptions();
    }
    if (!mounted) return;

    final isEdit = existing != null;
    int? selectedStudentId = isEdit ? BkHelper.asInt(existing['student_id']) : null;
    String selectedStudentLabel = isEdit
        ? '${existing['student_name'] ?? '-'} (${existing['class_name'] ?? '-'})'
        : '';

    final dateCtrl = TextEditingController(
      text: isEdit ? BkHelper.cleanStr(existing['date'], BkHelper.todayIso()) : BkHelper.todayIso(),
    );
    final titleCtrl = TextEditingController(text: isEdit ? (existing['title']?.toString() ?? '') : '');
    final descCtrl = TextEditingController(text: isEdit ? (existing['description']?.toString() ?? '') : '');
    final actionCtrl = TextEditingController(text: isEdit ? (existing['action_taken']?.toString() ?? '') : '');
    final notesCtrl = TextEditingController(text: isEdit ? (existing['notes']?.toString() ?? '') : '');
    int? selectedTypeId = isEdit && existing['violation_type_id'] != null
        ? BkHelper.asInt(existing['violation_type_id'])
        : null;
    int selectedPoints = isEdit ? BkHelper.asInt(existing['points']) : 0;
    String severity = isEdit ? (existing['severity_level']?.toString().toLowerCase() ?? 'ringan') : 'ringan';
    String status = isEdit ? (existing['status']?.toString() ?? 'Proses') : 'Proses';
    bool saving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 640, maxWidth: 480),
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
                          color: _accentRose.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.warning_amber_rounded, color: _accentRose, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isEdit ? 'Edit Catatan Pelanggaran' : 'Input Pelanggaran Siswa',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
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
                        // Pilih Siswa
                        InkWell(
                          onTap: () async {
                            final picked = await showBkStudentPickerDialog(
                              context,
                              students: _studentOptions,
                              selectedStudentId: selectedStudentId,
                            );
                            if (picked != null) {
                              setModalState(() {
                                selectedStudentId = picked.id;
                                selectedStudentLabel = '${picked.name} (${picked.className} • NIS ${picked.nis})';
                              });
                            }
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: InputDecorator(
                            decoration: bkInputDecoration('Peserta Didik *', prefixIcon: Icons.person_outline_rounded),
                            child: Text(
                              selectedStudentLabel.isNotEmpty ? selectedStudentLabel : 'Ketuk untuk mencari & memilih siswa...',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: selectedStudentLabel.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                                color: selectedStudentLabel.isNotEmpty ? AppColors.textPrimary : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Tanggal
                        TextField(
                          controller: dateCtrl,
                          readOnly: true,
                          onTap: () async {
                            final initial = DateTime.tryParse(dateCtrl.text) ?? DateTime.now();
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: initial,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setModalState(() {
                                dateCtrl.text =
                                    '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                              });
                            }
                          },
                          decoration: bkInputDecoration('Tanggal Kejadian *', prefixIcon: Icons.calendar_today_rounded),
                        ),
                        const SizedBox(height: 12),

                        if (_isPointsMode) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _accentRose.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: _accentRose.withValues(alpha: 0.25)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Jenis Pelanggaran (Master Poin) *',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    BkBadge(label: '+$selectedPoints Poin', color: _accentRose),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                DropdownButtonFormField<int?>(
                                  initialValue: _violationTypes.any((vt) => BkHelper.asInt(vt['id']) == selectedTypeId)
                                      ? selectedTypeId
                                      : null,
                                  isExpanded: true,
                                  decoration: bkInputDecoration('Pilih Jenis Pelanggaran'),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('-- Pilih Jenis Pelanggaran --', overflow: TextOverflow.ellipsis),
                                    ),
                                    ..._violationTypes.map((vt) {
                                      final id = BkHelper.asInt(vt['id']);
                                      final code = (vt['code']?.toString() ?? '').trim();
                                      final pts = BkHelper.asInt(vt['points']);
                                      return DropdownMenuItem<int?>(
                                        value: id,
                                        child: Text(
                                          '${code.isNotEmpty ? '[$code] ' : ''}${vt['title'] ?? '-'} (+$pts Poin)',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12.5),
                                        ),
                                      );
                                    }),
                                  ],
                                  onChanged: (val) {
                                    setModalState(() {
                                      selectedTypeId = val;
                                      if (val != null) {
                                        final matched = _violationTypes.firstWhere(
                                          (vt) => BkHelper.asInt(vt['id']) == val,
                                          orElse: () => {},
                                        );
                                        if (matched.isNotEmpty) {
                                          titleCtrl.text = matched['title']?.toString() ?? '';
                                          selectedPoints = BkHelper.asInt(matched['points']);
                                        }
                                      } else {
                                        titleCtrl.text = '';
                                        selectedPoints = 0;
                                      }
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ] else ...[
                          // Template Pelanggaran Umum
                          Text(
                            'Pilihan Cepat Pelanggaran Umum:',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _commonViolations.map((tpl) {
                              final clr = _severityColor(tpl['level']);
                              return InkWell(
                                onTap: () => setModalState(() {
                                  titleCtrl.text = tpl['title']!;
                                  severity = tpl['level']!;
                                }),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: clr.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: clr.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    tpl['title']!,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.w600, color: clr),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),

                          TextField(
                            controller: titleCtrl,
                            decoration: bkInputDecoration('Jenis / Judul Pelanggaran *', hint: 'Contoh: Terlambat Masuk Sekolah'),
                          ),
                          const SizedBox(height: 12),

                          // Tingkat Pelanggaran
                          Text(
                            'Tingkat Pelanggaran *',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (final lvl in const [('ringan', 'Ringan'), ('sedang', 'Sedang'), ('berat', 'Berat')])
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3),
                                    child: ChoiceChip(
                                      label: SizedBox(
                                        width: double.infinity,
                                        child: Text(lvl.$2, textAlign: TextAlign.center),
                                      ),
                                      selected: severity == lvl.$1,
                                      selectedColor: _severityColor(lvl.$1),
                                      labelStyle: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: severity == lvl.$1 ? Colors.white : AppColors.textPrimary,
                                      ),
                                      onSelected: (_) => setModalState(() => severity = lvl.$1),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],

                        TextField(
                          controller: descCtrl,
                          maxLines: 3,
                          decoration: bkInputDecoration('Deskripsi Kejadian *', hint: 'Uraikan kronologi kejadian pelanggaran...'),
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: actionCtrl,
                          maxLines: 2,
                          decoration: bkInputDecoration('Tindak Lanjut Guru BK *', hint: 'Contoh: Pembinaan lisan, konseling individu, pemanggilan ortu...'),
                        ),
                        const SizedBox(height: 12),

                        DropdownButtonFormField<String>(
                          initialValue: const ['Proses', 'Pemantauan', 'Selesai'].contains(status) ? status : 'Proses',
                          decoration: bkInputDecoration('Status Penanganan'),
                          items: const [
                            DropdownMenuItem(value: 'Proses', child: Text('Proses')),
                            DropdownMenuItem(value: 'Pemantauan', child: Text('Pemantauan')),
                            DropdownMenuItem(value: 'Selesai', child: Text('Selesai')),
                          ],
                          onChanged: (v) {
                            if (v != null) setModalState(() => status = v);
                          },
                        ),
                        const SizedBox(height: 12),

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
                          style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                          child: const Text('Batal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (selectedStudentId == null) {
                                    ScaffoldMessenger.of(this.context).showSnackBar(
                                      const SnackBar(content: Text('Pilih peserta didik terlebih dahulu.')),
                                    );
                                    return;
                                  }
                                  if (titleCtrl.text.trim().isEmpty ||
                                      descCtrl.text.trim().isEmpty ||
                                      actionCtrl.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(this.context).showSnackBar(
                                      const SnackBar(content: Text('Judul, deskripsi, dan tindak lanjut wajib diisi.')),
                                    );
                                    return;
                                  }
                                  setModalState(() => saving = true);
                                  try {
                                    final payload = {
                                      'student_id': selectedStudentId,
                                      'date': dateCtrl.text.trim(),
                                      'title': titleCtrl.text.trim(),
                                      'violation_type_id': _isPointsMode ? selectedTypeId : null,
                                      'points': _isPointsMode ? selectedPoints : 0,
                                      'severity_level': severity,
                                      'description': descCtrl.text.trim(),
                                      'action_taken': actionCtrl.text.trim(),
                                      'status': status,
                                      'notes': notesCtrl.text.trim(),
                                      'reporter_id': int.tryParse(_teacherId),
                                      'academic_year_id': _ay.id,
                                    };
                                    final res = isEdit
                                        ? await ApiService.put(
                                            ApiEndpoints.counselingViolationById(BkHelper.asInt(existing['id'])),
                                            payload,
                                          )
                                        : await ApiService.post(ApiEndpoints.counselingViolationsSubmit, payload);

                                    if (res.statusCode >= 200 && res.statusCode < 300) {
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      if (mounted) {
                                        ScaffoldMessenger.of(this.context).showSnackBar(
                                          SnackBar(
                                            backgroundColor: AppColors.success,
                                            content: Text(
                                              isEdit ? 'Catatan pelanggaran diperbarui.' : 'Pelanggaran siswa berhasil dicatat.',
                                            ),
                                          ),
                                        );
                                      }
                                      _fetchViolations();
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
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _accentRose,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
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

  Future<void> _deleteViolation(Map<String, dynamic> item) async {
    final ok = await showBkConfirmDeleteDialog(
      context,
      title: 'Hapus Catatan Pelanggaran?',
      message:
          'Apakah Anda yakin ingin menghapus pelanggaran "${item['title'] ?? '-'}" untuk ${item['student_name'] ?? '-'}?',
    );
    if (!ok) return;
    try {
      final res = await ApiService.delete(
        ApiEndpoints.counselingViolationById(BkHelper.asInt(item['id'])),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: AppColors.success, content: Text('Catatan pelanggaran berhasil dihapus.')),
          );
        }
        _fetchViolations();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal menghapus: $e')),
        );
      }
    }
  }

  void _showViolationDetail(Map<String, dynamic> v) {
    final sevColor = _severityColor(v['severity_level']?.toString());
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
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
                    child: Text(
                      v['title']?.toString() ?? 'Detail Pelanggaran',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 20)),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  BkBadge(label: _severityLabel(v['severity_level']?.toString()), color: sevColor),
                  BkBadge(
                    label: v['status']?.toString() ?? 'Proses',
                    color: _violationStatusColor(v['status']?.toString()),
                  ),
                ],
              ),
              const Divider(height: 20, color: AppColors.border),
              bkDetailRow('Nama Siswa', BkHelper.cleanStr(v['student_name'], '-')),
              bkDetailRow('NIS / Kelas', '${BkHelper.cleanStr(v['student_nis'], '-')} / ${BkHelper.cleanStr(v['class_name'], '-')}'),
              bkDetailRow('Tanggal', BkHelper.formatDateIndo(v['date']?.toString(), longMonth: true)),
              bkDetailRow('Pelapor / BK', BkHelper.cleanStr(v['reporter_name'], '-')),
              const SizedBox(height: 10),
              _detailBox('Deskripsi Kejadian', BkHelper.cleanStr(v['description'], '-')),
              _detailBox('Tindak Lanjut Guru BK', BkHelper.cleanStr(v['action_taken'], '-')),
              if (BkHelper.cleanStr(v['notes']).isNotEmpty)
                _detailBox('Catatan Tambahan', BkHelper.cleanStr(v['notes'])),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openViolationForm(existing: v);
                      },
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: _accentRose, foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Tutup'),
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

  Future<void> _openFollowUpDialog(Map<String, dynamic> report) async {
    const statusOptions = [
      'Menunggu Tindak Lanjut',
      'Dalam Proses Bimbingan',
      'Perlu Konseling Lanjutan',
      'Selesai',
    ];
    final currentStatus = report['counselor_status']?.toString() ?? '';
    String selectedStatus = statusOptions.contains(currentStatus) ? currentStatus : 'Dalam Proses Bimbingan';
    final followUpCtrl = TextEditingController(text: report['counselor_follow_up']?.toString() ?? '');
    bool saving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: _accentIndigo.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.support_agent_rounded, color: _accentIndigo, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Tindak Lanjut Guru BK',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    IconButton(
                      onPressed: saving ? null : () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const Divider(height: 18, color: AppColors.border),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${report['student_name'] ?? '-'} • Kelas ${report['class_name'] ?? '-'}',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        report['title']?.toString() ?? '-',
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: _accentRose),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        report['content']?.toString() ?? '-',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedStatus,
                  decoration: bkInputDecoration('Status Tindak Lanjut BK *'),
                  items: statusOptions.map((st) => DropdownMenuItem(value: st, child: Text(st))).toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => selectedStatus = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: followUpCtrl,
                  maxLines: 4,
                  decoration: bkInputDecoration(
                    'Catatan / Rencana Intervensi BK *',
                    hint: 'Tuliskan hasil konseling, arahan pembinaan, atau respon untuk Wali Kelas...',
                  ),
                ),
                const SizedBox(height: 16),
                Row(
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
                                if (followUpCtrl.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(this.context).showSnackBar(
                                    const SnackBar(content: Text('Mohon isi catatan tindak lanjut BK.')),
                                  );
                                  return;
                                }
                                setModalState(() => saving = true);
                                try {
                                  final res = await ApiService.put(
                                    ApiEndpoints.counselingTeacherReportFollowUp(BkHelper.asInt(report['id'])),
                                    {
                                      'counselor_id': int.tryParse(_teacherId),
                                      'counselor_follow_up': followUpCtrl.text.trim(),
                                      'counselor_status': selectedStatus,
                                    },
                                  );
                                  if (res.statusCode >= 200 && res.statusCode < 300) {
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    if (mounted) {
                                      ScaffoldMessenger.of(this.context).showSnackBar(
                                        const SnackBar(
                                          backgroundColor: AppColors.success,
                                          content: Text('Tindak lanjut BK berhasil disimpan & terintegrasi ke Wali Kelas.'),
                                        ),
                                      );
                                    }
                                    _fetchReports();
                                  } else {
                                    final body = jsonDecode(res.body);
                                    if (mounted) {
                                      ScaffoldMessenger.of(this.context).showSnackBar(
                                        SnackBar(
                                          backgroundColor: AppColors.danger,
                                          content: Text(body['error']?.toString() ?? 'Gagal menyimpan tindak lanjut.'),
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
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accentIndigo,
                          foregroundColor: Colors.white,
                          elevation: 0,
                        ),
                        icon: saving
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.save_rounded, size: 17),
                        label: const Text('Simpan Respon', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailBox(String title, String body) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
          ),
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
              'Kedisiplinan BK',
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
            tooltip: 'Segarkan',
            onPressed: () {
              if (activeTab == 0) {
                _fetchViolations();
                _fetchViolationTypes();
                _fetchPointsRecap();
              } else {
                _fetchReports();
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
            Tab(text: 'Input Pelanggaran (${_violations.length})'),
            Tab(text: 'Laporan Guru (${_reports.length})'),
          ],
        ),
      ),
      floatingActionButton: activeTab == 0
          ? FloatingActionButton.extended(
              onPressed: () => _openViolationForm(),
              backgroundColor: _accentRose,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: Text('Input Pelanggaran', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5)),
            )
          : null,
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildViolationsTab(),
          _buildTeacherReportsTab(),
        ],
      ),
    );
  }

  Future<void> _openMasterPointsSheet() async {
    await _fetchViolationTypes();
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          maxChildSize: 0.94,
          minChildSize: 0.5,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                child: Row(
                  children: [
                    const Icon(Icons.shield_rounded, color: _accentRose, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Master Poin Pelanggaran (${_violationTypes.length})',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await _openViolationTypeFormDialog();
                        await _fetchViolationTypes();
                        if (context.mounted) setSheetState(() {});
                      },
                      icon: const Icon(Icons.add_rounded, size: 16, color: _accentRose),
                      label: const Text('Tambah', style: TextStyle(color: _accentRose, fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              Expanded(
                child: _violationTypes.isEmpty
                    ? Center(
                        child: Text(
                          'Belum ada master jenis pelanggaran.\nKetuk "+ Tambah" di kanan atas.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.all(14),
                        itemCount: _violationTypes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final vt = _violationTypes[idx];
                          final code = (vt['code']?.toString() ?? '').trim();
                          final desc = (vt['description']?.toString() ?? '').trim();
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (code.isNotEmpty) ...[
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: AppColors.border),
                                              ),
                                              child: Text(code, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                                            ),
                                            const SizedBox(width: 6),
                                          ],
                                          BkBadge(label: '+${BkHelper.asInt(vt['points'])} Poin', color: _accentRose),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        vt['title']?.toString() ?? '-',
                                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                      if (desc.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(desc, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
                                      ],
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit',
                                  onPressed: () async {
                                    await _openViolationTypeFormDialog(existing: vt);
                                    await _fetchViolationTypes();
                                    if (context.mounted) setSheetState(() {});
                                  },
                                  icon: const Icon(Icons.edit_outlined, size: 18, color: _accentIndigo),
                                ),
                                IconButton(
                                  tooltip: 'Hapus',
                                  onPressed: () async {
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (dCtx) => AlertDialog(
                                        title: const Text('Hapus Jenis Pelanggaran?'),
                                        content: Text('Hapus "${vt['title']}" dari master poin?'),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Batal')),
                                          TextButton(
                                            onPressed: () => Navigator.pop(dCtx, true),
                                            child: const Text('Hapus', style: TextStyle(color: _accentRose, fontWeight: FontWeight.bold)),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (ok == true) {
                                      await ApiService.delete(ApiEndpoints.counselingViolationTypeById(BkHelper.asInt(vt['id'])));
                                      await _fetchViolationTypes();
                                      if (context.mounted) setSheetState(() {});
                                    }
                                  },
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: _accentRose),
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
    );
  }

  Future<void> _openViolationTypeFormDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final codeCtrl = TextEditingController(text: existing?['code']?.toString() ?? '');
    final titleCtrl = TextEditingController(text: existing?['title']?.toString() ?? '');
    final pointsCtrl = TextEditingController(text: isEdit ? '${BkHelper.asInt(existing['points'])}' : '5');
    final descCtrl = TextEditingController(text: existing?['description']?.toString() ?? '');
    bool saving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            isEdit ? 'Edit Master Poin' : 'Tambah Jenis & Poin',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: codeCtrl,
                        decoration: bkInputDecoration('Kode', hint: 'P01'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: pointsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: bkInputDecoration('Bobot Poin *'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  decoration: bkInputDecoration('Nama Jenis Pelanggaran *', hint: 'Contoh: Terlambat Masuk Sekolah'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: bkInputDecoration('Keterangan / Sanksi Standar (Opsional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      setModalState(() => saving = true);
                      try {
                        final payload = {
                          'code': codeCtrl.text.trim(),
                          'title': titleCtrl.text.trim(),
                          'points': int.tryParse(pointsCtrl.text.trim()) ?? 0,
                          'description': descCtrl.text.trim(),
                        };
                        final res = isEdit
                            ? await ApiService.put(
                                ApiEndpoints.counselingViolationTypeById(BkHelper.asInt(existing['id'])),
                                payload,
                              )
                            : await ApiService.post(ApiEndpoints.counselingViolationTypes, payload);
                        if (res.statusCode >= 200 && res.statusCode < 300 && ctx.mounted) {
                          Navigator.pop(ctx);
                        }
                      } finally {
                        if (context.mounted) setModalState(() => saving = false);
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: _accentRose, foregroundColor: Colors.white),
              child: Text(saving ? 'Menyimpan...' : 'Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPointsRecapSheet() async {
    await _fetchPointsRecap();
    if (!mounted) return;
    final searchCtrl = TextEditingController();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final items = _pointsRecap.where((r) {
            if (q.isEmpty) return true;
            return (r['student_name']?.toString().toLowerCase() ?? '').contains(q) ||
                (r['student_nis']?.toString().toLowerCase() ?? '').contains(q) ||
                (r['class_name']?.toString().toLowerCase() ?? '').contains(q);
          }).toList();

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.8,
            maxChildSize: 0.94,
            minChildSize: 0.5,
            builder: (_, scrollCtrl) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Rekap Poin Pelanggaran Siswa (${items.length})',
                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: searchCtrl,
                        onChanged: (_) => setSheetState(() {}),
                        decoration: bkInputDecoration('Cari nama siswa, NIS, atau kelas...', prefixIcon: Icons.search_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.border),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            'Belum ada akumulasi poin pelanggaran siswa.',
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.all(14),
                          itemCount: items.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final r = items[idx];
                            final pts = BkHelper.asInt(r['total_points']);
                            final ptsColor = pts >= 50
                                ? _accentRose
                                : pts >= 20
                                    ? AppColors.warning
                                    : _accentIndigo;
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.background,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          r['student_name']?.toString() ?? '-',
                                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                                        ),
                                        Text(
                                          'Kelas ${r['class_name'] ?? '-'} • NIS ${r['student_nis'] ?? '-'} • ${BkHelper.asInt(r['total_violations'])} Kasus',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  BkBadge(label: '$pts Poin', color: ptsColor),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildViolationsTab() {
    final filtered = _filteredViolations;
    return RefreshIndicator(
      onRefresh: _fetchViolations,
      child: _loadingViolations
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [
                if (_isPointsMode) ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _openMasterPointsSheet,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _accentRose,
                            side: const BorderSide(color: _accentRose),
                            backgroundColor: _accentRose.withValues(alpha: 0.06),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                          ),
                          icon: const Icon(Icons.shield_outlined, size: 17),
                          label: Text(
                            'Master Poin (${_violationTypes.length})',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _openPointsRecapSheet,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _accentIndigo,
                            side: const BorderSide(color: _accentIndigo),
                            backgroundColor: _accentIndigo.withValues(alpha: 0.06),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                          ),
                          icon: const Icon(Icons.leaderboard_rounded, size: 17),
                          label: Text(
                            'Rekap Poin (${_pointsRecap.length})',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                BkKpiGrid2x2(
                  children: [
                    BkStatCard(
                      label: 'Total Kasus',
                      value: '${BkHelper.asInt(_violationStats['total_violations'], _violations.length)}',
                      unit: 'Kasus',
                      subtitle: '${BkHelper.asInt(_violationStats['total_selesai'])} selesai',
                      icon: Icons.shield_outlined,
                      color: const Color(0xFF475569),
                    ),
                    BkStatCard(
                      label: 'Ringan',
                      value: '${BkHelper.asInt(_violationStats['total_ringan'])}',
                      unit: 'Kasus',
                      subtitle: 'Pembinaan awal',
                      icon: Icons.check_circle_outline_rounded,
                      color: AppColors.success,
                    ),
                    BkStatCard(
                      label: 'Sedang',
                      value: '${BkHelper.asInt(_violationStats['total_sedang'])}',
                      unit: 'Kasus',
                      subtitle: 'Pemantauan khusus',
                      icon: Icons.schedule_rounded,
                      color: AppColors.warning,
                    ),
                    BkStatCard(
                      label: 'Berat',
                      value: '${BkHelper.asInt(_violationStats['total_berat'])}',
                      unit: 'Kasus',
                      subtitle: 'Prioritas intervensi',
                      icon: Icons.warning_amber_rounded,
                      color: _accentRose,
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Search bar
                TextField(
                  controller: _violationSearchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Cari nama siswa, NIS, atau jenis pelanggaran...',
                    hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _accentRose),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 8),

                // Filter Tingkat
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in const [
                        ('all', 'Semua Tingkat'),
                        ('ringan', 'Ringan'),
                        ('sedang', 'Sedang'),
                        ('berat', 'Berat'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(entry.$2),
                            selected: _severityFilter == entry.$1,
                            selectedColor: entry.$1 == 'all' ? _accentRose : _severityColor(entry.$1),
                            labelStyle: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: _severityFilter == entry.$1 ? Colors.white : AppColors.textPrimary,
                            ),
                            onSelected: (_) => setState(() => _severityFilter = entry.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),

                // Filter Status & Kelas
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _violationStatusFilter,
                        isDense: true,
                        decoration: bkInputDecoration('Status'),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('Semua Status')),
                          DropdownMenuItem(value: 'Proses', child: Text('Proses')),
                          DropdownMenuItem(value: 'Pemantauan', child: Text('Pemantauan')),
                          DropdownMenuItem(value: 'Selesai', child: Text('Selesai')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _violationStatusFilter = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _violationClasses.contains(_violationClassFilter) ? _violationClassFilter : 'all',
                        isDense: true,
                        decoration: bkInputDecoration('Kelas'),
                        items: [
                          const DropdownMenuItem(value: 'all', child: Text('Semua Kelas')),
                          ..._violationClasses.map((c) => DropdownMenuItem(value: c, child: Text('Kelas $c'))),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _violationClassFilter = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (filtered.isEmpty)
                  const BkEmptyState(
                    icon: Icons.verified_user_outlined,
                    title: 'Belum Ada Catatan Pelanggaran',
                    subtitle: 'Tekan tombol Input Pelanggaran di kanan bawah untuk mencatat pelanggaran tata tertib siswa.',
                    color: _accentRose,
                  )
                else
                  ...filtered.map((v) {
                    final sevColor = _severityColor(v['severity_level']?.toString());
                    final stColor = _violationStatusColor(v['status']?.toString());
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: () => _showViolationDetail(v),
                        child: Padding(
                          padding: const EdgeInsets.all(13),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (_isPointsMode)
                                    BkBadge(label: '+${BkHelper.asInt(v['points'])} Poin', color: _accentRose)
                                  else
                                    BkBadge(label: _severityLabel(v['severity_level']?.toString()), color: sevColor),
                                  const SizedBox(width: 6),
                                  BkBadge(label: v['status']?.toString() ?? 'Proses', color: stColor),
                                  const Spacer(),
                                  Text(
                                    BkHelper.formatDateIndo(v['date']?.toString()),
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
                                    accentColor: sevColor,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          v['student_name']?.toString() ?? '-',
                                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          'Kelas ${v['class_name'] ?? '-'} • NIS ${BkHelper.cleanStr(v['student_nis'], '-')}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                v['title']?.toString() ?? '-',
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if (BkHelper.cleanStr(v['action_taken']).isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Tindak Lanjut: ${v['action_taken']}',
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
                                    onPressed: () => _openViolationForm(existing: v),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF1B3B6F),
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(Icons.edit_outlined, size: 15),
                                    label: const Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                  const SizedBox(width: 6),
                                  TextButton.icon(
                                    onPressed: () => _deleteViolation(v),
                                    style: TextButton.styleFrom(
                                      foregroundColor: _accentRose,
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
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

  Widget _buildTeacherReportsTab() {
    return RefreshIndicator(
      onRefresh: _fetchReports,
      child: _loadingReports
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                BkKpiGrid2x2(
                  children: [
                    BkStatCard(
                      label: 'Total Laporan',
                      value: '${BkHelper.asInt(_reportStats['total_reports'], _reports.length)}',
                      unit: 'Laporan',
                      subtitle: 'Dari Wali Kelas',
                      icon: Icons.assignment_outlined,
                      color: const Color(0xFF475569),
                    ),
                    BkStatCard(
                      label: 'Perlu Tindak Lanjut',
                      value: '${BkHelper.asInt(_reportStats['total_pending'])}',
                      unit: 'Kasus',
                      subtitle: 'Menunggu respon BK',
                      icon: Icons.pending_actions_rounded,
                      color: AppColors.warning,
                    ),
                    BkStatCard(
                      label: 'Dalam Bimbingan',
                      value: '${BkHelper.asInt(_reportStats['total_in_progress'])}',
                      unit: 'Siswa',
                      subtitle: 'Proses pendampingan',
                      icon: Icons.handshake_outlined,
                      color: const Color(0xFF1B3B6F),
                    ),
                    BkStatCard(
                      label: 'Selesai',
                      value: '${BkHelper.asInt(_reportStats['total_resolved'])}',
                      unit: 'Kasus',
                      subtitle: 'Kasus terselesaikan',
                      icon: Icons.check_circle_outline_rounded,
                      color: AppColors.success,
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Search & Filters
                TextField(
                  controller: _reportSearchCtrl,
                  onSubmitted: (_) => _fetchReports(),
                  decoration: InputDecoration(
                    hintText: 'Cari nama siswa, judul laporan, atau wali kelas...',
                    hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _accentIndigo),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18, color: _accentIndigo),
                      onPressed: _fetchReports,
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
                        initialValue: _reportClassFilter,
                        isDense: true,
                        decoration: bkInputDecoration('Kelas Binaan'),
                        items: [
                          const DropdownMenuItem(value: 'all', child: Text('Semua Kelas')),
                          ..._assignedClasses.map(
                            (c) => DropdownMenuItem(
                              value: c['id']?.toString() ?? '',
                              child: Text('Kelas ${c['class_name'] ?? '-'}'),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _reportClassFilter = v);
                            _fetchReports();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _reportStatusFilter,
                        isDense: true,
                        decoration: bkInputDecoration('Status BK'),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('Semua Status')),
                          DropdownMenuItem(value: 'pending', child: Text('Menunggu')),
                          DropdownMenuItem(value: 'proses', child: Text('Dalam Proses')),
                          DropdownMenuItem(value: 'selesai', child: Text('Selesai')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _reportStatusFilter = v);
                            _fetchReports();
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (_reports.isEmpty)
                  const BkEmptyState(
                    icon: Icons.mark_email_read_outlined,
                    title: 'Tidak Ada Laporan Pelanggaran',
                    subtitle: 'Belum ada laporan pelanggaran yang diteruskan oleh Wali Kelas untuk kelas binaan Anda.',
                    color: _accentIndigo,
                  )
                else
                  ..._reports.map((rep) {
                    final (stLabel, stColor) = _reportStatusMeta(rep['counselor_status']?.toString());
                    final bkFollowUp = BkHelper.cleanStr(rep['counselor_follow_up']);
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
                          Row(
                            children: [
                              BkBadge(label: 'Kelas ${rep['class_name'] ?? '-'}', color: const Color(0xFF475569)),
                              const SizedBox(width: 6),
                              BkBadge(label: stLabel, color: stColor),
                              const Spacer(),
                              Text(
                                BkHelper.formatDateIndo(rep['date']?.toString()),
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              BkStudentAvatar(
                                photo: rep['student_photo']?.toString(),
                                name: rep['student_name']?.toString() ?? 'S',
                                size: 38,
                                accentColor: _accentIndigo,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rep['student_name']?.toString() ?? '-',
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                    ),
                                    Text(
                                      'Wali Kelas: ${BkHelper.cleanStr(rep['homeroom_teacher_name'], '-')}',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            rep['title']?.toString() ?? '-',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            rep['content']?.toString() ?? '-',
                            style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                          ),
                          if (BkHelper.cleanStr(rep['sanction']).isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Sanksi Wali Kelas: ${rep['sanction']}',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.warning),
                            ),
                          ],
                          if (bkFollowUp.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: _accentIndigo.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _accentIndigo.withValues(alpha: 0.2)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Tindak Lanjut BK (${BkHelper.cleanStr(rep['counselor_name'], 'Guru BK')}):',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: _accentIndigo,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    bkFollowUp,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textPrimary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () => _openFollowUpDialog(rep),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _accentIndigo,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: const Icon(Icons.edit_note_rounded, size: 17),
                              label: Text(
                                bkFollowUp.isEmpty ? 'Berikan Tindak Lanjut BK' : 'Perbarui Tindak Lanjut BK',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
