import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';

class TeacherHomeroomScreen extends StatefulWidget {
  const TeacherHomeroomScreen({super.key});

  @override
  State<TeacherHomeroomScreen> createState() => _TeacherHomeroomScreenState();
}

class _TeacherHomeroomScreenState extends State<TeacherHomeroomScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final ImagePicker _picker = ImagePicker();

  bool _isLoading = true;
  String? _errorMessage;
  String _teacherId = '';
  int? _activeAcademicYearId;
  String _academicYearLabel = 'Tahun Ajaran Aktif';

  Map<String, dynamic>? _homeroomData;
  int? _selectedClassId;
  String _violationMode = 'severity';
  bool get _isPointsMode => _violationMode == 'points';
  List<Map<String, dynamic>> _violationTypes = [];

  // Filters Tab Daftar Siswa
  String _searchStudentQuery = '';
  String _genderFilter = 'ALL'; // 'ALL', 'L', 'P'

  // State Tab Rekap Presensi (Mode Tampilan: 'homeroom' | 'journal')
  String _attendanceViewMode = 'homeroom';

  // State Tab Keuangan / Tunggakan SPP
  Map<String, dynamic>? _financeData;
  bool _isLoadingFinance = false;
  String? _financeError;
  String _financeSearch = '';
  String _financeStatusFilter = 'all'; // 'all', 'menunggak', 'lunas'

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && _tabController.index == 5 && _financeData == null && !_isLoadingFinance) {
        _fetchHomeroomFinance();
      }
    });
    _initAndLoad();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _initAndLoad() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _selectedClassId = null;
      _financeData = null;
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

      // WAJIB ambil Tahun Ajaran Aktif terlebih dahulu agar kelas perwalian yang dimuat
      // benar-benar sesuai kelas binaan pada semester aktif saat ini (sama persis Web!)
      try {
        final ayRes = await ApiService.get(ApiEndpoints.activeAcademicYear);
        if (ayRes.statusCode == 200) {
          final ayData = jsonDecode(ayRes.body);
          if (ayData is Map<String, dynamic> && ayData['id'] != null) {
            _activeAcademicYearId = int.tryParse(ayData['id'].toString());
            final yr = (ayData['year'] ?? '').toString();
            final sem = (ayData['semester'] ?? '').toString();
            if (yr.isNotEmpty) {
              _academicYearLabel = sem.isNotEmpty ? '$yr ($sem)' : yr;
            }
          }
        }
      } catch (e) {
        debugPrint('Info: gagal mengambil academic-years/active: $e');
      }

      await _fetchHomeroomDetails();
      _loadViolationModeAndTypes();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Gagal memuat Portal Wali Kelas ($e).';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadViolationModeAndTypes() async {
    try {
      final spRes = await ApiService.get('${ApiEndpoints.baseUrl}/api/school-profile');
      if (spRes.statusCode == 200) {
        final spData = jsonDecode(spRes.body);
        if (spData is Map<String, dynamic>) {
          final mode = (spData['violation_mode'] ?? spData['data']?['violation_mode'] ?? 'severity').toString();
          if (mounted) {
            setState(() => _violationMode = mode == 'points' ? 'points' : 'severity');
          }
        }
      }
      final vtRes = await ApiService.get(ApiEndpoints.counselingViolationTypes);
      if (vtRes.statusCode == 200) {
        final vtData = jsonDecode(vtRes.body);
        if (vtData is Map<String, dynamic> && mounted) {
          setState(() {
            _violationTypes = (vtData['violation_types'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchHomeroomDetails({int? classId}) async {
    if (_teacherId.isEmpty) return;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final targetClassId = classId ?? _selectedClassId;
      final url = ApiEndpoints.teacherHomeroomDetails(
        _teacherId,
        classId: targetClassId,
        academicYearId: _activeAcademicYearId?.toString(),
      );
      final res = await ApiService.get(url);

      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _homeroomData = data;
            final selectedClass = data['selected_class'] as Map<String, dynamic>?;
            if (selectedClass != null && selectedClass['class_id'] != null) {
              _selectedClassId = _asInt(selectedClass['class_id']);
            }
          });
        }
        // Jika sedang di tab SPP, ikut segarkan data keuangan untuk kelas terpilih
        if (_tabController.index == 5) {
          _fetchHomeroomFinance(classIdOverride: _selectedClassId);
        }
      } else {
        if (mounted) {
          setState(() {
            _errorMessage = 'Gagal memuat data wali kelas (Status: ${res.statusCode}).';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Gagal terhubung ke backend ($e).';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchHomeroomFinance({int? classIdOverride}) async {
    if (_teacherId.isEmpty) return;
    setState(() {
      _isLoadingFinance = true;
      _financeError = null;
    });

    try {
      final cid = classIdOverride ?? _selectedClassId;
      final url = ApiEndpoints.teacherHomeroomFinance(
        _teacherId,
        classId: cid,
        academicYearId: _activeAcademicYearId,
      );
      final res = await ApiService.get(url);
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        if (json is Map<String, dynamic> && json['success'] == true) {
          setState(() => _financeData = json);
        } else {
          setState(() => _financeError = json['error']?.toString() ?? json['message']?.toString() ?? 'Gagal memuat data keuangan.');
        }
      } else {
        setState(() => _financeError = 'Gagal memuat data tunggakan SPP (Status ${res.statusCode}).');
      }
    } catch (e) {
      setState(() => _financeError = 'Gagal terhubung ke layanan keuangan ($e).');
    } finally {
      if (mounted) setState(() => _isLoadingFinance = false);
    }
  }

  int _asInt(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  double _asDouble(dynamic v, [double fallback = 0.0]) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? fallback;
  }

  String _formatRupiah(dynamic val) {
    final n = _asDouble(val).round();
    final isNeg = n < 0;
    final digits = n.abs().toString();
    final formatted = digits.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
    return '${isNeg ? '-' : ''}Rp $formatted';
  }

  Map<String, dynamic>? get _selectedClass => _homeroomData?['selected_class'] as Map<String, dynamic>?;
  List<dynamic> get _classesList => (_homeroomData?['classes'] as List<dynamic>?) ?? [];
  List<Map<String, dynamic>> get _allStudents =>
      ((_selectedClass?['students'] as List<dynamic>?) ?? []).whereType<Map<String, dynamic>>().toList();
  List<Map<String, dynamic>> get _schedulesList =>
      ((_selectedClass?['schedules'] as List<dynamic>?) ?? []).whereType<Map<String, dynamic>>().toList();
  List<Map<String, dynamic>> get _allNotes =>
      ((_selectedClass?['notes'] as List<dynamic>?) ?? []).whereType<Map<String, dynamic>>().toList();
  List<Map<String, dynamic>> get _achievementNotes =>
      _allNotes.where((n) => (n['category'] ?? '').toString() == 'Prestasi').toList();
  List<Map<String, dynamic>> get _disciplineNotes =>
      _allNotes.where((n) => (n['category'] ?? '').toString() != 'Prestasi').toList();
  List<Map<String, dynamic>> get _counselorViolations =>
      ((_selectedClass?['counselor_violations'] as List<dynamic>?) ?? []).whereType<Map<String, dynamic>>().toList();

  List<Map<String, dynamic>> get _filteredStudents {
    return _allStudents.where((s) {
      if (_genderFilter != 'ALL') {
        final sex = (s['sex'] ?? '').toString().toUpperCase().trim();
        final isMale = sex == 'L' || sex == 'LAKI-LAKI' || sex == 'PRIA' || sex == 'MALE' || sex == 'M';
        if (_genderFilter == 'L' && !isMale) return false;
        if (_genderFilter == 'P' && isMale) return false;
      }
      if (_searchStudentQuery.trim().isNotEmpty) {
        final q = _searchStudentQuery.toLowerCase().trim();
        final name = (s['name'] ?? '').toString().toLowerCase();
        final nis = (s['nis'] ?? '').toString().toLowerCase();
        final nisn = (s['nisn'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !nis.contains(q) && !nisn.contains(q)) return false;
      }
      return true;
    }).toList();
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

  // ===========================================================================
  // MODAL 1: INPUT / EDIT REKAP PRESENSI MANUAL WALI KELAS (PERSIS WEB)
  // ===========================================================================
  Future<void> _openEditAttendanceScreen() async {
    final sc = _selectedClass;
    if (sc == null || _allStudents.isEmpty) {
      _showSnack('Belum ada data siswa di kelas ini.', isError: true);
      return;
    }

    final ayFromClass = _asInt(sc['academic_year_id']);
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _HomeroomAttendanceInputScreen(
          classId: _asInt(sc['class_id']),
          className: (sc['class_name'] ?? '-').toString(),
          academicYearId: ayFromClass > 0 ? ayFromClass : (_activeAcademicYearId ?? 0),
          students: _allStudents,
        ),
      ),
    );

    if (saved == true) {
      setState(() => _attendanceViewMode = 'homeroom');
      await _fetchHomeroomDetails(classId: _selectedClassId);
      _showSnack('Rekap presensi siswa berhasil disimpan!');
    }
  }

  // ===========================================================================
  // MODAL 2: TAMBAH PRESTASI / PELANGGARAN SISWA (PERSIS WEB HomeroomView.tsx)
  // ===========================================================================
  Future<void> _openAddNoteModal({required String defaultCategory}) async {
    final sc = _selectedClass;
    if (sc == null) return;
    final isPrestasi = defaultCategory == 'Prestasi';

    int? selectedStudentId;
    int? selectedViolationTypeId;
    int selectedViolationPoints = 0;
    String dateStr = DateTime.now().toIso8601String().split('T')[0];
    String level = 'Sekolah';
    String status = 'Selesai';
    String certificateUrl = '';
    String certificateName = '';
    bool isUploadingCert = false;
    bool isSubmitting = false;

    final titleCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    final sanctionCtrl = TextEditingController();
    final followUpCtrl = TextEditingController();

    const levelOptions = [
      'Sekolah',
      'Kecamatan',
      'Kabupaten/Kota',
      'Provinsi',
      'Nasional',
      'Internasional',
    ];
    const statusOptions = [
      'Selesai',
      'Dalam Pembinaan',
      'Panggilan Orang Tua',
    ];

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> pickAndUploadCertificate(ImageSource source) async {
              try {
                final picked = await _picker.pickImage(
                  source: source,
                  maxWidth: 1280,
                  maxHeight: 1280,
                  imageQuality: 85,
                );
                if (picked == null) return;

                setModalState(() => isUploadingCert = true);
                final bytes = await picked.readAsBytes();
                final b64 = 'data:image/jpeg;base64,${base64Encode(bytes)}';

                final res = await ApiService.post(ApiEndpoints.uploadFile, {
                  'image': b64,
                  'category': 'certificates',
                });
                final data = jsonDecode(res.body);
                if ((res.statusCode == 200 || res.statusCode == 201) && data['url'] != null) {
                  setModalState(() {
                    certificateUrl = data['url'].toString();
                    certificateName = picked.name;
                  });
                  _showSnack('Sertifikat berhasil diunggah!');
                } else {
                  _showSnack(data['error']?.toString() ?? 'Gagal mengunggah sertifikat.', isError: true);
                }
              } catch (e) {
                _showSnack('Gagal mengunggah sertifikat: $e', isError: true);
              } finally {
                if (ctx.mounted) setModalState(() => isUploadingCert = false);
              }
            }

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
                        color: isPrestasi ? const Color(0xFF92400E) : const Color(0xFF9F1239),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              isPrestasi ? Icons.emoji_events_rounded : Icons.gavel_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isPrestasi ? 'Tambah Data Prestasi' : 'Catat Pelanggaran Siswa',
                                  style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                                Text(
                                  'Kelas ${sc['class_name'] ?? '-'}',
                                  style: GoogleFonts.plusJakartaSans(color: Colors.white70, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
                            icon: const Icon(Icons.close_rounded, color: Colors.white),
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
                            // Pilih Siswa Binaan
                            Text('Siswa Terkait *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<int>(
                              initialValue: selectedStudentId,
                              isExpanded: true,
                              hint: const Text('-- Pilih Siswa Binaan --', style: TextStyle(fontSize: 12.5)),
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: Colors.white,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                              items: _allStudents.map((st) {
                                final sid = _asInt(st['id']);
                                return DropdownMenuItem<int>(
                                  value: sid,
                                  child: Text(
                                    '${st['name']} (NIS: ${st['nis'] ?? '-'})',
                                    style: const TextStyle(fontSize: 12.5),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }).toList(),
                              onChanged: (v) => setModalState(() => selectedStudentId = v),
                            ),
                            const SizedBox(height: 12),

                            if (!isPrestasi && _isPointsMode) ...[
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF1F2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFECDD3)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Pilih Jenis Pelanggaran (Master Poin BK)',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                            color: const Color(0xFF9F1239),
                                          ),
                                        ),
                                        if (selectedViolationPoints > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppColors.danger,
                                              borderRadius: BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              '+$selectedViolationPoints Poin',
                                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    DropdownButtonFormField<int?>(
                                      initialValue: _violationTypes.any((vt) => _asInt(vt['id']) == selectedViolationTypeId)
                                          ? selectedViolationTypeId
                                          : null,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: Colors.white,
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      ),
                                      items: [
                                        const DropdownMenuItem<int?>(
                                          value: null,
                                          child: Text('-- Pilih dari Master Poin --', style: TextStyle(fontSize: 12)),
                                        ),
                                        ..._violationTypes.map((vt) {
                                          final id = _asInt(vt['id']);
                                          final code = (vt['code']?.toString() ?? '').trim();
                                          final pts = _asInt(vt['points']);
                                          return DropdownMenuItem<int?>(
                                            value: id,
                                            child: Text(
                                              '${code.isNotEmpty ? '[$code] ' : ''}${vt['title'] ?? '-'} (+$pts Poin)',
                                              style: const TextStyle(fontSize: 12),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          );
                                        }),
                                      ],
                                      onChanged: (val) {
                                        setModalState(() {
                                          selectedViolationTypeId = val;
                                          if (val != null) {
                                            final matched = _violationTypes.firstWhere(
                                              (vt) => _asInt(vt['id']) == val,
                                              orElse: () => {},
                                            );
                                            if (matched.isNotEmpty) {
                                              titleCtrl.text = matched['title']?.toString() ?? '';
                                              selectedViolationPoints = _asInt(matched['points']);
                                            }
                                          } else {
                                            selectedViolationPoints = 0;
                                          }
                                        });
                                      },
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      'Bobot poin mengikuti Master Poin resmi Guru BK (tidak dapat diubah oleh Wali Kelas).',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 10, color: const Color(0xFF9F1239)),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],

                            // Judul Prestasi / Pelanggaran
                            Text(
                              isPrestasi ? 'Nama Prestasi / Kejuaraan *' : 'Jenis Pelanggaran / Masalah *',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: titleCtrl,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: isPrestasi
                                    ? 'Contoh: Juara 1 Olimpiade Sains Nasional (OSN)...'
                                    : 'Contoh: Terlambat Masuk Sekolah Lebih dari 3 Kali...',
                                hintStyle: const TextStyle(fontSize: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Tanggal + Tingkat / Status
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Tanggal', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 6),
                                      InkWell(
                                        onTap: () async {
                                          final init = DateTime.tryParse(dateStr) ?? DateTime.now();
                                          final picked = await showDatePicker(
                                            context: ctx,
                                            initialDate: init,
                                            firstDate: DateTime(2020),
                                            lastDate: DateTime(2035),
                                          );
                                          if (picked != null) {
                                            String pad(int n) => n.toString().padLeft(2, '0');
                                            setModalState(() {
                                              dateStr = '${picked.year}-${pad(picked.month)}-${pad(picked.day)}';
                                            });
                                          }
                                        },
                                        child: InputDecorator(
                                          decoration: InputDecoration(
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                            suffixIcon: const Icon(Icons.calendar_today_rounded, size: 16),
                                          ),
                                          child: Text(dateStr, style: const TextStyle(fontSize: 12.5)),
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
                                      Text(
                                        isPrestasi ? 'Tingkat Prestasi' : 'Status Penanganan',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                                      ),
                                      const SizedBox(height: 6),
                                      DropdownButtonFormField<String>(
                                        initialValue: isPrestasi ? level : status,
                                        isExpanded: true,
                                        decoration: InputDecoration(
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                        ),
                                        items: (isPrestasi ? levelOptions : statusOptions)
                                            .map((item) => DropdownMenuItem(
                                                  value: item,
                                                  child: Text(item, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                                ))
                                            .toList(),
                                        onChanged: (v) {
                                          if (v == null) return;
                                          setModalState(() {
                                            if (isPrestasi) {
                                              level = v;
                                            } else {
                                              status = v;
                                            }
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Khusus Prestasi: Upload Foto Sertifikat / Piagam
                            if (isPrestasi) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.emoji_events_outlined, size: 16, color: Color(0xFFD97706)),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Upload Bukti Sertifikat / Piagam (Opsional)',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: const Color(0xFF78350F)),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    if (isUploadingCert)
                                      const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2)))
                                    else if (certificateUrl.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: const Color(0xFFA7F3D0)),
                                        ),
                                        child: Column(
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(Icons.check_circle_rounded, size: 16, color: AppColors.success),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    certificateName.isNotEmpty ? certificateName : 'Sertifikat terunggah',
                                                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF065F46)),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                IconButton(
                                                  padding: EdgeInsets.zero,
                                                  constraints: const BoxConstraints(),
                                                  icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.danger),
                                                  onPressed: () => setModalState(() {
                                                    certificateUrl = '';
                                                    certificateName = '';
                                                  }),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(8),
                                              child: Image.network(
                                                ApiEndpoints.resolveMediaUrl(certificateUrl),
                                                height: 110,
                                                width: double.infinity,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () => pickAndUploadCertificate(ImageSource.gallery),
                                              style: OutlinedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                foregroundColor: const Color(0xFF92400E),
                                                side: const BorderSide(color: Color(0xFFFCD34D)),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                              ),
                                              icon: const Icon(Icons.photo_library_outlined, size: 16),
                                              label: const Text('Galeri HP', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () => pickAndUploadCertificate(ImageSource.camera),
                                              style: OutlinedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                foregroundColor: const Color(0xFF92400E),
                                                side: const BorderSide(color: Color(0xFFFCD34D)),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                              ),
                                              icon: const Icon(Icons.camera_alt_outlined, size: 16),
                                              label: const Text('Kamera', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ] else ...[
                              // Khusus Pelanggaran: Sanksi & Tindak Lanjut
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF1F2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFECDD3)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Sanksi / Konsekuensi yang Diberikan', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: const Color(0xFF881337))),
                                    const SizedBox(height: 6),
                                    TextField(
                                      controller: sanctionCtrl,
                                      style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                                      decoration: InputDecoration(
                                        hintText: 'Contoh: Teguran lisan, tugas kebersihan, poin pelanggaran...',
                                        hintStyle: const TextStyle(fontSize: 11.5),
                                        filled: true,
                                        fillColor: Colors.white,
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text('Tindak Lanjut & Rencana Pembinaan', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: const Color(0xFF881337))),
                                    const SizedBox(height: 6),
                                    TextField(
                                      controller: followUpCtrl,
                                      style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                                      decoration: InputDecoration(
                                        hintText: 'Contoh: Pemantauan kehadiran 2 minggu bersama Guru BK...',
                                        hintStyle: const TextStyle(fontSize: 11.5),
                                        filled: true,
                                        fillColor: Colors.white,
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],

                            // Uraian / Keterangan
                            Text(
                              isPrestasi ? 'Keterangan / Deskripsi Prestasi' : 'Uraian Catatan / Kejadian',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: contentCtrl,
                              maxLines: 3,
                              style: GoogleFonts.plusJakartaSans(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Tuliskan rincian informasi lebih detail...',
                                hintStyle: const TextStyle(fontSize: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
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
                            onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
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
                              onPressed: (isSubmitting || isUploadingCert)
                                  ? null
                                  : () async {
                                      if (selectedStudentId == null) {
                                        _showSnack('Pilih siswa binaan terlebih dahulu!', isError: true);
                                        return;
                                      }
                                      if (titleCtrl.text.trim().isEmpty) {
                                        _showSnack(
                                          isPrestasi ? 'Nama prestasi wajib diisi!' : 'Jenis pelanggaran wajib diisi!',
                                          isError: true,
                                        );
                                        return;
                                      }
                                      setModalState(() => isSubmitting = true);
                                      try {
                                        final payload = {
                                          'class_id': _asInt(sc['class_id']),
                                          'teacher_id': int.tryParse(_teacherId) ?? _teacherId,
                                          'academic_year_id': _activeAcademicYearId ?? sc['academic_year_id'],
                                          'student_id': selectedStudentId,
                                          'category': defaultCategory,
                                          'title': titleCtrl.text.trim(),
                                          'content': contentCtrl.text.trim(),
                                          'date': dateStr,
                                          'level': isPrestasi ? level : null,
                                          'certificate_file': isPrestasi && certificateUrl.isNotEmpty ? certificateUrl : null,
                                          'certificate_name': isPrestasi && certificateName.isNotEmpty ? certificateName : null,
                                          'sanction': !isPrestasi ? sanctionCtrl.text.trim() : null,
                                          'follow_up': !isPrestasi ? followUpCtrl.text.trim() : null,
                                          'violation_type_id': (!isPrestasi && _isPointsMode) ? selectedViolationTypeId : null,
                                          'status': status,
                                        };
                                        final res = await ApiService.post(ApiEndpoints.teacherHomeroomNotesSubmit, payload);
                                        if (!ctx.mounted) return;
                                        if (res.statusCode == 200 || res.statusCode == 201) {
                                          Navigator.pop(ctx, true);
                                        } else {
                                          final err = jsonDecode(res.body);
                                          _showSnack(err['error']?.toString() ?? 'Gagal menyimpan catatan.', isError: true);
                                          setModalState(() => isSubmitting = false);
                                        }
                                      } catch (e) {
                                        if (!ctx.mounted) return;
                                        _showSnack('Gagal menyimpan: $e', isError: true);
                                        setModalState(() => isSubmitting = false);
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isPrestasi ? const Color(0xFFD97706) : const Color(0xFFE11D48),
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
                                  : const Icon(Icons.save_rounded, size: 17),
                              label: Text(
                                isSubmitting
                                    ? 'Menyimpan...'
                                    : (isPrestasi ? 'Simpan Prestasi' : 'Simpan Pelanggaran'),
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

    titleCtrl.dispose();
    contentCtrl.dispose();
    sanctionCtrl.dispose();
    followUpCtrl.dispose();

    if (saved == true) {
      await _fetchHomeroomDetails(classId: _selectedClassId);
      _showSnack(isPrestasi ? 'Data prestasi siswa berhasil disimpan!' : 'Catatan pelanggaran siswa berhasil disimpan!');
    }
  }

  Future<void> _handleDeleteNote(int noteId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Hapus Catatan?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: const Text('Data prestasi / pelanggaran ini akan dihapus permanen dari sistem.'),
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
      final res = await ApiService.delete(ApiEndpoints.teacherHomeroomNoteDelete(noteId));
      if (res.statusCode == 200) {
        await _fetchHomeroomDetails(classId: _selectedClassId);
        _showSnack('Catatan berhasil dihapus.');
      } else {
        _showSnack('Gagal menghapus catatan.', isError: true);
      }
    } catch (e) {
      _showSnack('Terjadi kesalahan: $e', isError: true);
    }
  }

  // ===========================================================================
  // MODAL 3: DETAIL BIODATA & KELUARGA SISWA BINAAN
  // ===========================================================================
  void _showStudentDetailModal(Map<String, dynamic> s) {
    final photoUrl = ApiEndpoints.resolveMediaUrl(s['photo']?.toString());
    final name = (s['name'] ?? '-').toString();
    final families = ((s['families'] as List<dynamic>?) ?? []).whereType<Map<String, dynamic>>().toList();
    final att = s['attendance'] as Map<String, dynamic>?;
    final sexRaw = (s['sex'] ?? '').toString().toUpperCase();
    final gender = (sexRaw.startsWith('L') || sexRaw == 'MALE' || sexRaw == 'M') ? 'Laki-laki' : 'Perempuan';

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
                  color: AppColors.primaryDark,
                ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                    backgroundImage: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image')) ? NetworkImage(photoUrl) : null,
                    child: (photoUrl.isEmpty || photoUrl.startsWith('data:image'))
                        ? Text(name.isNotEmpty ? name[0].toUpperCase() : 'S', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18))
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                        Text(
                          'Kelas ${_selectedClass?['class_name'] ?? '-'} • NIS: ${s['nis'] ?? '-'}',
                          style: GoogleFonts.plusJakartaSans(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStudentDetailRow('NIS / NISN', '${s['nis'] ?? '-'} / ${s['nisn'] ?? '-'}'),
                    _buildStudentDetailRow('NIK', (s['nik'] ?? '-').toString()),
                    _buildStudentDetailRow('Jenis Kelamin', gender),
                    _buildStudentDetailRow('Tempat, Tgl Lahir', '${s['birth_place'] ?? '-'}, ${s['birthday'] ?? '-'}'),
                    _buildStudentDetailRow('Agama / Gol. Darah', '${s['religion'] ?? '-'} / ${s['blood_type'] ?? '-'}'),
                    _buildStudentDetailRow('Asal Sekolah', (s['school_origin'] ?? '-').toString()),
                    _buildStudentDetailRow('No. HP / WA', (s['phone'] ?? '-').toString()),
                    _buildStudentDetailRow('Email', (s['email'] ?? '-').toString()),
                    _buildStudentDetailRow('Alamat', (s['address'] ?? '-').toString()),
                    _buildStudentDetailRow(
                      'Presensi Kelas',
                      '${s['attendance_rate'] ?? 100}% (H:${att?['hadir'] ?? 0}, S:${att?['sakit'] ?? 0}, I:${att?['izin'] ?? 0}, A:${att?['alpa'] ?? 0})',
                    ),
                    const SizedBox(height: 12),
                    Text('Data Orang Tua / Keluarga', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.primary)),
                    const SizedBox(height: 8),
                    if (families.isNotEmpty)
                      ...families.map((f) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F5F9),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('${f['relationship'] ?? 'Wali'}: ${f['name'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                    Text((f['life_status'] ?? 'Hidup').toString(), style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.success, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text('Pekerjaan: ${f['occupation'] ?? '-'} • Telp: ${f['phone'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
                              ],
                            ),
                          ))
                    else if ((s['parent_name'] ?? '').toString().isNotEmpty && s['parent_name'] != '-')
                      Text('Wali: ${s['parent_name']} (Telp: ${s['parent_phone'] ?? '-'})', style: GoogleFonts.plusJakartaSans(fontSize: 12.5))
                    else
                      Text('Belum ada data keluarga terdaftar.', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted)),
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
  // MODAL 4: KARTU SPP 12 BULAN SISWA (PERSIS WEB)
  // ===========================================================================
  Future<void> _showSppCardModal(Map<String, dynamic> student) async {
    final studentId = _asInt(student['id']);
    Map<String, dynamic>? cardData;
    bool isLoadingCard = true;
    bool didLoad = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!didLoad) {
            didLoad = true;
            Future(() async {
              try {
                final res = await ApiService.get(ApiEndpoints.studentSppCard(studentId, academicYearId: _activeAcademicYearId));
                if (res.statusCode == 200) {
                  final json = jsonDecode(res.body);
                  if (json is Map<String, dynamic> && json['success'] == true) {
                    cardData = json['data'] as Map<String, dynamic>?;
                  }
                }
              } catch (_) {}
              if (ctx.mounted) setModalState(() => isLoadingCard = false);
            });
          }

          final ganjil = ((cardData?['semester_ganjil'] as List<dynamic>?) ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          final genap = ((cardData?['semester_genap'] as List<dynamic>?) ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          final cardSummary = cardData?['summary'] as Map<String, dynamic>?;
          final tarifInfo = cardData?['tarif_info'] as Map<String, dynamic>?;
          final hasMonths = ganjil.isNotEmpty || genap.isNotEmpty;

          Widget buildMonthTile(Map<String, dynamic> m, int fallbackIdx) {
            final statusStr = (m['status'] ?? '').toString().toLowerCase();
            final isPaid = m['is_paid'] == true || statusStr == 'lunas';
            final monthName = (m['nama_bulan'] ?? m['month_name'] ?? m['bulan'] ?? 'Bulan $fallbackIdx').toString();
            final amount = m['nominal_akhir'] ?? m['amount'] ?? m['nominal'] ?? 0;
            final tglBayar = (m['tanggal_bayar'] ?? '').toString();
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
              title: Text(monthName, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
              subtitle: Text(
                isPaid && tglBayar.isNotEmpty
                    ? '${_formatRupiah(amount)} • Dibayar: $tglBayar'
                    : _formatRupiah(amount),
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isPaid ? const Color(0xFFECFDF5) : const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isPaid ? 'Lunas' : 'Belum Bayar',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isPaid ? AppColors.success : AppColors.danger),
                ),
              ),
            );
          }

          return Dialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.of(ctx).size.height * 0.84,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFF0369A1),
                    ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('KARTU SPP 12 BULAN', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white70)),
                            Text('${student['name'] ?? '-'}', style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                          ],
                        ),
                      ),
                      IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                    ],
                  ),
                ),
                Flexible(
                  child: isLoadingCard
                      ? const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
                      : !hasMonths
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if ((tarifInfo?['message'] ?? '').toString().isNotEmpty)
                                    Text(
                                      tarifInfo!['message'].toString(),
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                                    )
                                  else
                                    Text(
                                      student['is_lunas'] == true
                                          ? 'Seluruh tagihan SPP siswa ini sudah LUNAS.'
                                          : 'Tunggakan: ${student['spp_unpaid_count'] ?? 0} bulan (${_formatRupiah(student['spp_unpaid_amount'])})',
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                  if (student['spp_unpaid_list'] is List && (student['spp_unpaid_list'] as List).isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'Bulan belum terbayar: ${(student['spp_unpaid_list'] as List).join(', ')}',
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          : ListView(
                              padding: const EdgeInsets.only(bottom: 18),
                              shrinkWrap: true,
                              children: [
                                if (cardSummary != null)
                                  Container(
                                    margin: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3F5F9),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppColors.border),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text('Terbayar', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textSecondary)),
                                              Text(_formatRupiah(cardSummary['total_terbayar'] ?? 0), style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.success)),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text('Sisa Tunggakan', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textSecondary)),
                                              Text(_formatRupiah(cardSummary['total_tunggakan'] ?? 0), style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.danger)),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (ganjil.isNotEmpty) ...[
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                                    child: Text('SEMESTER GANJIL', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primary)),
                                  ),
                                  ...ganjil.asMap().entries.map((e) => Column(
                                        children: [
                                          buildMonthTile(e.value, e.key + 1),
                                          if (e.key < ganjil.length - 1) const Divider(height: 1, indent: 16, endIndent: 16),
                                        ],
                                      )),
                                ],
                                if (genap.isNotEmpty) ...[
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                                    child: Text('SEMESTER GENAP', style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primary)),
                                  ),
                                  ...genap.asMap().entries.map((e) => Column(
                                        children: [
                                          buildMonthTile(e.value, e.key + 7),
                                          if (e.key < genap.length - 1) const Divider(height: 1, indent: 16, endIndent: 16),
                                        ],
                                      )),
                                ],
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

  void _showCertificatePreview(String rawUrl, String name) {
    final resolved = ApiEndpoints.resolveMediaUrl(rawUrl);
    if (resolved.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name.isNotEmpty ? name : 'Bukti Sertifikat Prestasi',
                      style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.65),
              child: InteractiveViewer(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  child: Image.network(
                    resolved,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.description_outlined, color: Colors.white70, size: 48),
                          SizedBox(height: 8),
                          Text('Berkas sertifikat (PDF/Non-gambar) tersimpan di server', style: TextStyle(color: Colors.white70, fontSize: 12), textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final className = (_selectedClass?['class_name'] ?? 'Wali Kelas').toString();
    final room = (_selectedClass?['room'] ?? '').toString().trim();
    final scAy = (_selectedClass?['academic_year'] ?? '').toString().trim();
    final scSem = (_selectedClass?['semester'] ?? '').toString().trim();
    final effectiveAyLabel = scAy.isNotEmpty
        ? (scSem.isNotEmpty ? '$scAy ($scSem)' : scAy)
        : _academicYearLabel;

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
              'Portal Wali Kelas ($className)',
              style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            Text(
              room.isNotEmpty ? '$effectiveAyLabel • Ruang $room' : effectiveAyLabel,
              style: GoogleFonts.plusJakartaSans(color: AppColors.textMuted, fontSize: 10.5),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: () {
              _fetchHomeroomDetails(classId: _selectedClassId);
              if (_tabController.index == 5) _fetchHomeroomFinance(classIdOverride: _selectedClassId);
            },
            tooltip: 'Segarkan Data',
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          indicatorWeight: 3,
          labelStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
          tabs: [
            Tab(text: 'Siswa (${_allStudents.length})'),
            const Tab(text: 'Rekap Presensi'),
            const Tab(text: 'Jadwal'),
            Tab(text: 'Prestasi (${_achievementNotes.length})'),
            Tab(text: 'Pelanggaran (${_disciplineNotes.length + _counselorViolations.length})'),
            const Tab(text: 'Tunggakan SPP'),
          ],
        ),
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

    final isHomeroom = _homeroomData?['is_homeroom'] == true;
    if (!isHomeroom || _classesList.isEmpty || _selectedClass == null) {
      return RefreshIndicator(
        onRefresh: _initAndLoad,
        child: ListView(
          padding: const EdgeInsets.all(32),
          children: [
            const SizedBox(height: 60),
            Icon(Icons.assignment_ind_outlined, size: 64, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text('Bukan Wali Kelas Aktif', textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
            const SizedBox(height: 8),
            Text(
              (_homeroomData?['message'] ?? 'Anda belum ditugaskan sebagai Wali Kelas pada semester aktif ini di sistem SIAKAD.').toString(),
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Selector Kelas jika mengampu lebih dari 1 kelas pada semester aktif
        if (_classesList.length > 1)
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _classesList.map((c) {
                  final cid = _asInt(c['class_id']);
                  final cname = (c['class_name'] ?? 'Kelas').toString();
                  final count = c['student_count'] ?? 0;
                  final isCurrent = _selectedClassId == cid;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: isCurrent,
                      label: Text('Kelas $cname ($count siswa)'),
                      selectedColor: AppColors.primary,
                      labelStyle: TextStyle(
                        color: isCurrent ? Colors.white : AppColors.textPrimary,
                        fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                      onSelected: (val) {
                        if (val && _selectedClassId != cid) {
                          setState(() {
                            _selectedClassId = cid;
                            _financeData = null;
                          });
                          _fetchHomeroomDetails(classId: cid);
                        }
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildStudentsTab(),
              _buildAttendanceTab(),
              _buildScheduleTab(),
              _buildAchievementsTab(),
              _buildDisciplineTab(),
              _buildFinanceTab(),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 1: DAFTAR SISWA BINAAN
  // ===========================================================================
  Widget _buildStudentsTab() {
    final students = _filteredStudents;
    final total = _asInt(_selectedClass?['total_students'], _allStudents.length);
    final male = _asInt(_selectedClass?['male_count']);
    final female = _asInt(_selectedClass?['female_count']);

    return RefreshIndicator(
      onRefresh: () => _fetchHomeroomDetails(classId: _selectedClassId),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Ringkasan 3 angka
          Row(
            children: [
              _buildMiniSummaryPill('Total Siswa', '$total', AppColors.primary),
              const SizedBox(width: 8),
              _buildMiniSummaryPill('Laki-laki', '$male', const Color(0xFF0284C7)),
              const SizedBox(width: 8),
              _buildMiniSummaryPill('Perempuan', '$female', const Color(0xFFDB2777)),
            ],
          ),
          const SizedBox(height: 12),

          // Search + Gender Filter
          TextField(
            onChanged: (val) => setState(() => _searchStudentQuery = val),
            style: GoogleFonts.plusJakartaSans(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Cari siswa binaan (Nama / NIS / NISN)...',
              prefixIcon: const Icon(Icons.search, size: 20),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildGenderChip('Semua ($total)', 'ALL'),
              const SizedBox(width: 8),
              _buildGenderChip('Laki-laki ($male)', 'L'),
              const SizedBox(width: 8),
              _buildGenderChip('Perempuan ($female)', 'P'),
            ],
          ),
          const SizedBox(height: 12),

          if (students.isEmpty)
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
              child: Center(
                child: Text('Tidak ada siswa binaan yang cocok.', style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary)),
              ),
            )
          else
            ...students.map((s) {
              final name = (s['name'] ?? '-').toString();
              final nis = (s['nis'] ?? '-').toString();
              final nisn = (s['nisn'] ?? '-').toString();
              final sexRaw = (s['sex'] ?? '').toString().toUpperCase();
              final isMale = sexRaw.startsWith('L') || sexRaw == 'MALE' || sexRaw == 'M';
              final rate = s['attendance_rate'] ?? 100;
              final photoUrl = ApiEndpoints.resolveMediaUrl(s['photo']?.toString());
              final pName = (s['parent_name'] ?? '').toString();

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  onTap: () => _showStudentDetailModal(s),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 21,
                          backgroundColor: (isMale ? AppColors.primary : const Color(0xFFDB2777)).withValues(alpha: 0.12),
                          backgroundImage: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image')) ? NetworkImage(photoUrl) : null,
                          child: (photoUrl.isEmpty || photoUrl.startsWith('data:image'))
                              ? Text(
                                  name.isNotEmpty ? name[0].toUpperCase() : 'S',
                                  style: TextStyle(fontWeight: FontWeight.bold, color: isMale ? AppColors.primary : const Color(0xFFDB2777)),
                                )
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textPrimary)),
                              const SizedBox(height: 2),
                              Text('NIS: $nis • NISN: $nisn • ${isMale ? 'L' : 'P'}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
                              if (pName.isNotEmpty && pName != '-')
                                Text('Wali: $pName', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$rate%',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.success),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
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

  // ===========================================================================
  // TAB 2: REKAP PRESENSI KELAS + INPUT REKAP PRESENSI MANUAL (PERSIS WEB)
  // ===========================================================================
  Widget _buildAttendanceTab() {
    final sc = _selectedClass;
    final isJournalMode = _attendanceViewMode == 'journal';
    final summary = (isJournalMode
            ? (sc?['journal_attendance_summary'] ?? sc?['attendance_summary'])
            : (sc?['homeroom_attendance_summary'] ?? sc?['attendance_summary']))
        as Map<String, dynamic>?;

    final rate = summary?['attendance_rate']?.toString() ?? '100';
    final present = _asInt(summary?['total_present']);
    final sick = _asInt(summary?['total_sick']);
    final permit = _asInt(summary?['total_permit']);
    final absent = _asInt(summary?['total_absent']);
    final dispen = _asInt(summary?['total_dispensation']);

    return RefreshIndicator(
      onRefresh: () => _fetchHomeroomDetails(classId: _selectedClassId),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Switcher Rekap Wali Kelas vs Jurnal Guru Mapel
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _attendanceViewMode = 'homeroom'),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: !isJournalMode ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'Rekap Wali Kelas',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: !isJournalMode ? AppColors.primary : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _attendanceViewMode = 'journal'),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: isJournalMode ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'Jurnal Guru Mapel',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isJournalMode ? AppColors.primary : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Kartu Ringkasan Kehadiran + Tombol Input Rekap Presensi
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isJournalMode ? 'Kehadiran (Jurnal Mapel)' : 'Kehadiran (Rekap Wali Kelas)',
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                        ),
                        Text(
                          '$rate%',
                          style: GoogleFonts.plusJakartaSans(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.primary),
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      onPressed: _openEditAttendanceScreen,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.edit_calendar_rounded, size: 17),
                      label: Text('Input Rekap', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildAttCounterBox('Hadir', present, const Color(0xFF059669), const Color(0xFFECFDF5)),
                    const SizedBox(width: 6),
                    _buildAttCounterBox('Sakit', sick, const Color(0xFFD97706), const Color(0xFFFFFBEB)),
                    const SizedBox(width: 6),
                    _buildAttCounterBox('Izin', permit, const Color(0xFF1B3B6F), const Color(0xFFEFF6FF)),
                    const SizedBox(width: 6),
                    _buildAttCounterBox('Alpa', absent, const Color(0xFFE11D48), const Color(0xFFFFF1F2)),
                    const SizedBox(width: 6),
                    _buildAttCounterBox('Dispen', dispen, const Color(0xFF1B3B6F), const Color(0xFFEEF2F8)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          Text('Rincian Presensi per Siswa (${_allStudents.length})', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
          const SizedBox(height: 10),

          ..._allStudents.asMap().entries.map((entry) {
            final idx = entry.key;
            final st = entry.value;
            final att = (isJournalMode
                    ? st['journal_attendance']
                    : (st['homeroom_attendance'] ?? st['attendance']))
                as Map<String, dynamic>?;
            final stRate = isJournalMode ? (st['journal_attendance_rate'] ?? 100) : (st['homeroom_attendance_rate'] ?? st['attendance_rate'] ?? 100);
            final h = _asInt(att?['hadir']);
            final s = _asInt(att?['sakit']);
            final i = _asInt(att?['izin']);
            final a = _asInt(att?['alpa']);
            final d = _asInt(att?['dispensasi']);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('${idx + 1}. ', style: GoogleFonts.jetBrainsMono(fontSize: 11.5, color: AppColors.textMuted)),
                      Expanded(
                        child: Text(
                          (st['name'] ?? '-').toString(),
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '$stRate%',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _asDouble(stRate) >= 85 ? AppColors.success : AppColors.warning,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildSmallAttChip('H: $h', const Color(0xFF059669)),
                      _buildSmallAttChip('S: $s', const Color(0xFFD97706)),
                      _buildSmallAttChip('I: $i', const Color(0xFF1B3B6F)),
                      _buildSmallAttChip('A: $a', const Color(0xFFE11D48)),
                      _buildSmallAttChip('D: $d', const Color(0xFF1B3B6F)),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 3: JADWAL PELAJARAN KELAS BINAAN
  // ===========================================================================
  Widget _buildScheduleTab() {
    final schedules = _schedulesList;
    if (schedules.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text('Belum ada jadwal pelajaran yang terdaftar untuk kelas ini.', style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary)),
        ),
      );
    }

    final totalJp = schedules.fold<int>(0, (acc, sc) => acc + _asInt(sc['credit_hours'], 2));
    return RefreshIndicator(
      onRefresh: () => _fetchHomeroomDetails(classId: _selectedClassId),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Total Beban Belajar Kelas', style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.primaryDark)),
                Text('$totalJp JP • ${schedules.length} Sesi', style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.primary)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ...schedules.map((sch) {
            final day = (sch['day'] ?? '-').toString();
            final sub = (sch['subject_name'] ?? 'Mata Pelajaran').toString();
            final teacher = (sch['teacher_full_name'] ?? sch['teacher_name'] ?? 'Guru Pengajar').toString();
            final time = '${sch['start_time'] ?? ''} - ${sch['end_time'] ?? ''}';
            final jp = _asInt(sch['credit_hours'], 2);

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
              child: Row(
                children: [
                  Container(
                    width: 64,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                    alignment: Alignment.center,
                    child: Text(day, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: AppColors.primary, fontSize: 11.5)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sub, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
                        const SizedBox(height: 2),
                        Text(teacher, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
                        Text('$time • $jp JP', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted)),
                      ],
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

  // ===========================================================================
  // TAB 4: PRESTASI SISWA + INPUT PRESTASI & UPLOAD SERTIFIKAT (PERSIS WEB)
  // ===========================================================================
  Widget _buildAchievementsTab() {
    final items = _achievementNotes;

    return RefreshIndicator(
      onRefresh: () => _fetchHomeroomDetails(classId: _selectedClassId),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header + Tombol Tambah Prestasi
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _openAddNoteModal(defaultCategory: 'Prestasi'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add_circle_outline_rounded, size: 19),
              label: Text('Tambah Data Prestasi Siswa', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ),
          const SizedBox(height: 14),

          if (items.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Column(
                children: [
                  const Icon(Icons.emoji_events_outlined, size: 48, color: Color(0xFFD97706)),
                  const SizedBox(height: 10),
                  Text('Belum Ada Catatan Prestasi', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(
                    'Catat prestasi akademik maupun non-akademik siswa binaan Anda melalui tombol di atas.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            )
          else
            ...items.map((nt) {
              final certFile = (nt['certificate_file'] ?? '').toString().trim();
              final certName = (nt['certificate_name'] ?? '').toString().trim();

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFFCD34D))),
                          child: Text(
                            'Tingkat ${nt['level'] ?? 'Sekolah'}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: const Color(0xFF92400E)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text((nt['date'] ?? '-').toString(), style: GoogleFonts.jetBrainsMono(fontSize: 11, color: AppColors.textMuted)),
                        const Spacer(),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.danger),
                          onPressed: () => _handleDeleteNote(_asInt(nt['id'])),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text((nt['title'] ?? '-').toString(), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.textPrimary)),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.person_outline_rounded, size: 14, color: AppColors.primary),
                        const SizedBox(width: 4),
                        Text(
                          '${nt['student_name'] ?? '-'} ${nt['student_nis'] != null ? '(NIS: ${nt['student_nis']})' : ''}',
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
                        ),
                      ],
                    ),
                    if ((nt['content'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(nt['content'].toString(), style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4)),
                    ],
                    if (certFile.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: () => _showCertificatePreview(certFile, certName),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFA7F3D0)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.visibility_outlined, size: 14, color: Color(0xFF047857)),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  certName.isNotEmpty ? 'Lihat Sertifikat: $certName' : 'Lihat Bukti Sertifikat',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: const Color(0xFF047857)),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 5: DISIPLIN & PELANGGARAN + INPUT PELANGGARAN (PERSIS WEB)
  // ===========================================================================
  Widget _buildDisciplineTab() {
    final notes = _disciplineNotes;
    final bkViolations = _counselorViolations;

    return RefreshIndicator(
      onRefresh: () => _fetchHomeroomDetails(classId: _selectedClassId),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Tombol Catat Pelanggaran Siswa
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _openAddNoteModal(defaultCategory: 'Pelanggaran'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE11D48),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add_circle_outline_rounded, size: 19),
              label: Text('Catat Pelanggaran / Pembinaan Siswa', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ),
          const SizedBox(height: 16),

          // Bagian 1: Catatan Pelanggaran Wali Kelas
          Text('Catatan Wali Kelas (${notes.length})', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 8),

          if (notes.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_rounded, color: AppColors.success, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Belum ada catatan pelanggaran dari Wali Kelas untuk kelas ini.',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            )
          else
            ...notes.map((nt) {
              final statusVal = (nt['status'] ?? 'Selesai').toString();
              final isDone = statusVal.toLowerCase().contains('selesai');
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECDD3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isDone ? const Color(0xFFECFDF5) : const Color(0xFFFFF1F2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            statusVal,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isDone ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ),
                        if (_isPointsMode && _asInt(nt['points']) > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.danger,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '+${_asInt(nt['points'])} Poin',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Text((nt['date'] ?? '-').toString(), style: GoogleFonts.jetBrainsMono(fontSize: 11, color: AppColors.textMuted)),
                        const Spacer(),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.danger),
                          onPressed: () => _handleDeleteNote(_asInt(nt['id'])),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text((nt['title'] ?? '-').toString(), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(
                      'Siswa: ${nt['student_name'] ?? '-'}',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
                    ),
                    if ((nt['content'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(nt['content'].toString(), style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary)),
                    ],
                    if ((nt['sanction'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text('Sanksi: ${nt['sanction']}', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF9F1239))),
                    ],
                    if ((nt['follow_up'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text('Tindak Lanjut: ${nt['follow_up']}', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
                    ],
                    if ((nt['counselor_follow_up'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          'Respon Guru BK (${nt['counselor_name'] ?? 'BK'}): ${nt['counselor_follow_up']}',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.primaryDark),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),

          // Bagian 2: Laporan Pelanggaran dari Guru BK
          if (bkViolations.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Laporan Disiplin Guru BK (${bkViolations.length})', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            ...bkViolations.map((v) {
              final sev = (v['severity_level'] ?? 'ringan').toString().toLowerCase();
              final sevColor = sev == 'berat'
                  ? AppColors.danger
                  : (sev == 'sedang' ? const Color(0xFFD97706) : AppColors.info);

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (_isPointsMode)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                            child: Text('+${_asInt(v['points'])} POIN', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.danger)),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: sevColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                            child: Text(sev.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: sevColor)),
                          ),
                        Text((v['date'] ?? '-').toString(), style: GoogleFonts.jetBrainsMono(fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text((v['title'] ?? v['violation_name'] ?? 'Pelanggaran').toString(), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5)),
                    Text('Siswa: ${v['student_name'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
                    if ((v['description'] ?? '').toString().trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(v['description'].toString(), style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
                      ),
                    if ((v['action_taken'] ?? '').toString().trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Tindakan BK: ${v['action_taken']}', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF047857))),
                      ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 6: TUNGGAKAN SPP & KEUANGAN (DATA RIIL /api/teacher/homeroom-finance)
  // ===========================================================================
  Widget _buildFinanceTab() {
    if (_isLoadingFinance) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_financeError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 42),
              const SizedBox(height: 10),
              Text(_financeError!, textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary)),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () => _fetchHomeroomFinance(classIdOverride: _selectedClassId),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.refresh, color: Colors.white, size: 16),
                label: const Text('Muat Ulang', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    final summary = _financeData?['summary'] as Map<String, dynamic>?;
    final rawStudents = ((_financeData?['students'] as List<dynamic>?) ?? []).whereType<Map<String, dynamic>>().toList();
    final filtered = rawStudents.where((st) {
      if (_financeStatusFilter == 'menunggak' && st['is_lunas'] == true) return false;
      if (_financeStatusFilter == 'lunas' && st['is_lunas'] != true) return false;
      if (_financeSearch.trim().isNotEmpty) {
        final q = _financeSearch.toLowerCase().trim();
        final name = (st['name'] ?? '').toString().toLowerCase();
        final nis = (st['nis'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !nis.contains(q)) return false;
      }
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _fetchHomeroomFinance(classIdOverride: _selectedClassId),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Ringkasan Keuangan SPP Kelas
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
                    Text('Tarif SPP: ${_formatRupiah(summary?['tarif_spp_nominal'] ?? 0)} / bln', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary)),
                    Text('${summary?['persentase_kelancaran'] ?? 100}% Lancar', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.success)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildMiniSummaryPill('Lunas', '${summary?['total_lunas'] ?? 0}', AppColors.success),
                    const SizedBox(width: 8),
                    _buildMiniSummaryPill('Menunggak', '${summary?['total_menunggak'] ?? 0}', AppColors.danger),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFFFFF1F2), borderRadius: BorderRadius.circular(10)),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Total Tunggakan SPP', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF9F1239))),
                          Text(_formatRupiah(summary?['total_nominal_spp'] ?? 0), style: GoogleFonts.plusJakartaSans(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.danger)),
                        ],
                      ),
                      if (_asDouble(summary?['total_nominal_non_spp']) > 0) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Tagihan Non-SPP', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF92400E))),
                            Text(_formatRupiah(summary?['total_nominal_non_spp'] ?? 0), style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: const Color(0xFFD97706))),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Filter & Search
          TextField(
            onChanged: (v) => setState(() => _financeSearch = v),
            style: GoogleFonts.plusJakartaSans(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Cari nama atau NIS siswa...',
              prefixIcon: const Icon(Icons.search, size: 19),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildFinanceFilterChip('Semua (${rawStudents.length})', 'all'),
              const SizedBox(width: 8),
              _buildFinanceFilterChip('Menunggak', 'menunggak'),
              const SizedBox(width: 8),
              _buildFinanceFilterChip('Lunas', 'lunas'),
            ],
          ),
          const SizedBox(height: 12),

          if (filtered.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
              child: const Center(child: Text('Tidak ada data pembayaran yang cocok.')),
            )
          else
            ...filtered.map((st) {
              final isLunas = st['is_lunas'] == true;
              final unpaidCount = _asInt(st['spp_unpaid_count']);
              final unpaidList = (st['spp_unpaid_list'] is List) ? (st['spp_unpaid_list'] as List).join(', ') : '';
              final nonSppDetails = (st['non_spp_details'] ?? '').toString().trim();
              final badgeLabel = isLunas
                  ? 'Lunas'
                  : (unpaidCount > 0 ? 'Tunggak $unpaidCount Bln' : 'Tagihan Non-SPP');

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () => _showSppCardModal(st),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: isLunas ? AppColors.border : const Color(0xFFFECDD3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text((st['name'] ?? '-').toString(), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
                                  Text('NIS: ${st['nis'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isLunas ? const Color(0xFFECFDF5) : const Color(0xFFFFF1F2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                badgeLabel,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isLunas ? AppColors.success : AppColors.danger),
                              ),
                            ),
                          ],
                        ),
                        if (!isLunas) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  unpaidList.isNotEmpty
                                      ? 'Bulan: $unpaidList'
                                      : (nonSppDetails.isNotEmpty ? nonSppDetails : '-'),
                                  style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _formatRupiah(st['total_tunggakan'] ?? st['spp_unpaid_amount'] ?? 0),
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.danger),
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
      ),
    );
  }

  Widget _buildMiniSummaryPill(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
            Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildGenderChip(String label, String key) {
    final sel = _genderFilter == key;
    return ChoiceChip(
      selected: sel,
      label: Text(label, style: TextStyle(fontSize: 11.5, color: sel ? Colors.white : AppColors.textPrimary, fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
      selectedColor: AppColors.primary,
      onSelected: (_) => setState(() => _genderFilter = key),
    );
  }

  Widget _buildFinanceFilterChip(String label, String key) {
    final sel = _financeStatusFilter == key;
    return ChoiceChip(
      selected: sel,
      label: Text(label, style: TextStyle(fontSize: 11.5, color: sel ? Colors.white : AppColors.textPrimary, fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
      selectedColor: AppColors.primary,
      onSelected: (_) => setState(() => _financeStatusFilter = key),
    );
  }

  Widget _buildAttCounterBox(String label, int val, Color fg, Color bg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: fg.withValues(alpha: 0.2))),
        child: Column(
          children: [
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 9.5, fontWeight: FontWeight.w600, color: fg)),
            Text('$val', style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: fg)),
          ],
        ),
      ),
    );
  }

  Widget _buildSmallAttChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
    );
  }

  Widget _buildStudentDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// HALAMAN INPUT / EDIT REKAP PRESENSI MANUAL WALI KELAS (PERSIS WEB)
// ============================================================================
class _HomeroomAttendanceInputScreen extends StatefulWidget {
  final int classId;
  final String className;
  final int academicYearId;
  final List<Map<String, dynamic>> students;

  const _HomeroomAttendanceInputScreen({
    required this.classId,
    required this.className,
    required this.academicYearId,
    required this.students,
  });

  @override
  State<_HomeroomAttendanceInputScreen> createState() => _HomeroomAttendanceInputScreenState();
}

class _HomeroomAttendanceInputScreenState extends State<_HomeroomAttendanceInputScreen> {
  final Map<int, Map<String, TextEditingController>> _controllers = {};
  final Map<int, String?> _existingNotes = {};
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    for (final st in widget.students) {
      final sid = int.tryParse((st['id'] ?? '').toString()) ?? 0;
      final att = (st['homeroom_attendance'] ?? st['attendance']) as Map<String, dynamic>?;
      final noteStr = att?['notes']?.toString().trim();
      _existingNotes[sid] = (noteStr != null && noteStr.isNotEmpty) ? noteStr : null;
      _controllers[sid] = {
        'hadir': TextEditingController(text: '${att?['hadir'] ?? 0}'),
        'sakit': TextEditingController(text: '${att?['sakit'] ?? 0}'),
        'izin': TextEditingController(text: '${att?['izin'] ?? 0}'),
        'alpa': TextEditingController(text: '${att?['alpa'] ?? 0}'),
        'dispensasi': TextEditingController(text: '${att?['dispensasi'] ?? 0}'),
      };
    }
  }

  @override
  void dispose() {
    for (final map in _controllers.values) {
      for (final c in map.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    try {
      final attendances = _controllers.entries.map((entry) {
        final sid = entry.key;
        final m = entry.value;
        int parseField(String key) => int.tryParse(m[key]!.text.trim()) ?? 0;
        return {
          'student_id': sid,
          'hadir': parseField('hadir'),
          'sakit': parseField('sakit'),
          'izin': parseField('izin'),
          'alpa': parseField('alpa'),
          'dispensasi': parseField('dispensasi'),
          'notes': _existingNotes[sid],
        };
      }).toList();

      final payload = {
        'class_id': widget.classId,
        'academic_year_id': widget.academicYearId > 0 ? widget.academicYearId : null,
        'attendances': attendances,
      };

      final res = await ApiService.post(ApiEndpoints.teacherHomeroomAttendanceSave, payload);
      if (!mounted) return;
      if (res.statusCode == 200) {
        Navigator.pop(context, true);
      } else {
        final err = jsonDecode(res.body);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text(err['error']?.toString() ?? 'Gagal menyimpan rekap presensi.')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppColors.danger, content: Text('Kesalahan jaringan: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Input Rekap Presensi', style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17)),
            Text('Kelas ${widget.className} • ${widget.students.length} Siswa', style: GoogleFonts.plusJakartaSans(color: AppColors.textMuted, fontSize: 11)),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _isSaving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: _isSaving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.save_rounded),
              label: Text(
                _isSaving ? 'Menyimpan Rekap Presensi...' : 'Simpan Rekap Presensi Kelas',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: widget.students.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, idx) {
          final st = widget.students[idx];
          final sid = int.tryParse((st['id'] ?? '').toString()) ?? 0;
          final map = _controllers[sid]!;

          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${idx + 1}. ${st['name'] ?? '-'}',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
                Text('NIS: ${st['nis'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildNumInput('Hadir', map['hadir']!, const Color(0xFF059669)),
                    const SizedBox(width: 6),
                    _buildNumInput('Sakit', map['sakit']!, const Color(0xFFD97706)),
                    const SizedBox(width: 6),
                    _buildNumInput('Izin', map['izin']!, const Color(0xFF1B3B6F)),
                    const SizedBox(width: 6),
                    _buildNumInput('Alpa', map['alpa']!, const Color(0xFFE11D48)),
                    const SizedBox(width: 6),
                    _buildNumInput('Dispen', map['dispensasi']!, const Color(0xFF1B3B6F)),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildNumInput(String label, TextEditingController ctrl, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 4),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: color, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
