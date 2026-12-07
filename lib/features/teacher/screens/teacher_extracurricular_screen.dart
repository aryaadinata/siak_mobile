import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../services/journal_photo_watermark_service.dart';

class TeacherExtracurricularScreen extends StatefulWidget {
  const TeacherExtracurricularScreen({super.key});

  @override
  State<TeacherExtracurricularScreen> createState() => _TeacherExtracurricularScreenState();
}

class _TeacherExtracurricularScreenState extends State<TeacherExtracurricularScreen> {
  static const List<String> _memberRoles = [
    'Ketua',
    'Wakil Ketua',
    'Sekretaris',
    'Bendahara',
    'Anggota',
  ];

  final ImagePicker _picker = ImagePicker();

  bool _isLoading = true;
  bool _isLoadingDetail = false;
  String? _errorMessage;
  String _teacherId = '';
  String _teacherName = 'Pembina Ekstrakurikuler';
  String? _frontTitle;
  String? _backTitle;
  SchoolWatermarkInfo _schoolInfo = const SchoolWatermarkInfo(locationName: 'Area Sekolah');

  // Daftar Ekskul yang dibina
  List<Map<String, dynamic>> _extracurriculars = [];
  int? _selectedExtraId;

  // Tab aktif: 'members' | 'programs' | 'activities' | 'recap'
  String _activeTab = 'members';
  // Sub-tab Peserta: 'approved' | 'pending'
  String _memberSubTab = 'approved';

  // Data detail ekstra terpilih
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _activities = [];
  List<Map<String, dynamic>> _advisors = [];
  int _recapTotalSessions = 0;
  List<Map<String, dynamic>> _recapList = [];

  // Cache daftar seluruh siswa sekolah untuk Modal Tambah Peserta
  List<Map<String, dynamic>> _allSchoolStudents = [];

  // Pencarian per Tab
  final TextEditingController _memberSearchCtrl = TextEditingController();
  final TextEditingController _activitySearchCtrl = TextEditingController();
  final TextEditingController _recapSearchCtrl = TextEditingController();
  String _memberSearch = '';
  String _activitySearch = '';
  String _recapSearch = '';

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  @override
  void dispose() {
    _memberSearchCtrl.dispose();
    _activitySearchCtrl.dispose();
    _recapSearchCtrl.dispose();
    super.dispose();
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

  Map<String, dynamic>? get _selectedExtra {
    if (_extracurriculars.isEmpty) return null;
    if (_selectedExtraId != null) {
      for (final e in _extracurriculars) {
        if (_asInt(e['id']) == _selectedExtraId) return e;
      }
    }
    return _extracurriculars.first;
  }

  String get _formattedAdvisorName {
    final myId = _asInt(_teacherId);
    Map<String, dynamic>? adv;
    for (final a in _advisors) {
      if (_asInt(a['teacher_id']) == myId) {
        adv = a;
        break;
      }
    }
    adv ??= _advisors.isNotEmpty ? _advisors.first : null;

    final rawBase = (adv?['teacher_name'] ?? _teacherName).toString().trim().replaceAll(RegExp(r',\s*$'), '');
    final f = (adv?['front_title'] ?? _frontTitle ?? '').toString().trim();
    final b = (adv?['back_title'] ?? _backTitle ?? '').toString().trim();
    var res = f.isNotEmpty ? '$f ' : '';
    res += rawBase;
    if (b.isNotEmpty) res += ', $b';
    return res.trim().isNotEmpty ? res.trim() : 'Pembina Ekstrakurikuler';
  }

  List<Map<String, dynamic>> get _approvedMembers =>
      _members.where((m) => (m['status'] ?? '').toString() == 'approved').toList();

  List<Map<String, dynamic>> get _pendingMembers =>
      _members.where((m) => (m['status'] ?? '').toString() == 'pending').toList();

  List<Map<String, dynamic>> get _filteredMembers {
    final base = _memberSubTab == 'approved' ? _approvedMembers : _pendingMembers;
    if (_memberSearch.trim().isEmpty) return base;
    final q = _memberSearch.toLowerCase().trim();
    return base.where((m) {
      final name = (m['student_name'] ?? '').toString().toLowerCase();
      final nis = (m['nis'] ?? '').toString().toLowerCase();
      final cls = (m['class_name'] ?? '').toString().toLowerCase();
      final role = (m['role'] ?? m['member_role'] ?? '').toString().toLowerCase();
      return name.contains(q) || nis.contains(q) || cls.contains(q) || role.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredActivities {
    if (_activitySearch.trim().isEmpty) return _activities;
    final q = _activitySearch.toLowerCase().trim();
    return _activities.where((a) {
      final title = (a['title'] ?? '').toString().toLowerCase();
      final desc = (a['description'] ?? '').toString().toLowerCase();
      final loc = (a['location'] ?? '').toString().toLowerCase();
      final dt = (a['activity_date'] ?? '').toString().toLowerCase();
      return title.contains(q) || desc.contains(q) || loc.contains(q) || dt.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredRecap {
    if (_recapSearch.trim().isEmpty) return _recapList;
    final q = _recapSearch.toLowerCase().trim();
    return _recapList.where((rc) {
      final name = (rc['student_name'] ?? '').toString().toLowerCase();
      final nis = (rc['nis'] ?? '').toString().toLowerCase();
      final cls = (rc['class_name'] ?? '').toString().toLowerCase();
      return name.contains(q) || nis.contains(q) || cls.contains(q);
    }).toList();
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
      _teacherName = (user?['name'] ?? 'Pembina Ekstrakurikuler').toString();
      _frontTitle = user?['front_title']?.toString();
      _backTitle = user?['back_title']?.toString();

      // Muat profil sekolah untuk watermark foto latihan secara paralel
      JournalPhotoWatermarkService.fetchSchoolInfo().then((info) {
        if (mounted) _schoolInfo = info;
      });

      await _loadTeacherExtracurriculars();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Gagal memuat data ekstrakurikuler ($e).';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadTeacherExtracurriculars() async {
    if (_teacherId.isEmpty) return;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final res = await ApiService.get(ApiEndpoints.teacherExtracurriculars(_teacherId));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = (decoded is List ? decoded : <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .toList();
        _extracurriculars = list;
        if (list.isNotEmpty) {
          final stillExists = _selectedExtraId != null && list.any((e) => _asInt(e['id']) == _selectedExtraId);
          _selectedExtraId = stillExists ? _selectedExtraId : _asInt(list.first['id']);
          await _loadExtraDetails(_selectedExtraId!);
        } else {
          _selectedExtraId = null;
          _members = [];
          _programs = [];
          _activities = [];
          _recapList = [];
          _recapTotalSessions = 0;
        }
      } else {
        _errorMessage = 'Gagal memuat ekstrakurikuler (Status: ${res.statusCode}).';
      }
    } catch (e) {
      _errorMessage = 'Gagal terhubung ke server ($e).';
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadExtraDetails(int extraId) async {
    if (mounted) setState(() => _isLoadingDetail = true);
    try {
      final responses = await Future.wait([
        ApiService.get(ApiEndpoints.extraMembers(extraId)),
        ApiService.get(ApiEndpoints.extraPrograms(extraId)),
        ApiService.get(ApiEndpoints.extraActivities(extraId)),
        ApiService.get(ApiEndpoints.extraAttendanceRecap(extraId)),
        ApiService.get(ApiEndpoints.extraDetail(extraId)),
      ]);

      if (responses[0].statusCode == 200) {
        final d = jsonDecode(responses[0].body);
        if (d is List) _members = d.whereType<Map<String, dynamic>>().toList();
      }
      if (responses[1].statusCode == 200) {
        final d = jsonDecode(responses[1].body);
        if (d is List) _programs = d.whereType<Map<String, dynamic>>().toList();
      }
      if (responses[2].statusCode == 200) {
        final d = jsonDecode(responses[2].body);
        if (d is List) _activities = d.whereType<Map<String, dynamic>>().toList();
      }
      if (responses[3].statusCode == 200) {
        final d = jsonDecode(responses[3].body);
        if (d is Map<String, dynamic>) {
          _recapTotalSessions = _asInt(d['total_sessions']);
          _recapList = ((d['recap'] as List<dynamic>?) ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
        }
      }
      if (responses[4].statusCode == 200) {
        final d = jsonDecode(responses[4].body);
        if (d is Map<String, dynamic>) {
          _advisors = ((d['advisors'] as List<dynamic>?) ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
        }
      }
    } catch (e) {
      debugPrint('Error loading extra details: $e');
    } finally {
      if (mounted) setState(() => _isLoadingDetail = false);
    }
  }

  Future<void> _refreshCurrentExtra() async {
    final extra = _selectedExtra;
    if (extra == null) {
      await _loadTeacherExtracurriculars();
    } else {
      await _loadExtraDetails(_asInt(extra['id']));
    }
  }

  // Helper tangkap foto + GPS + burn watermark (Persis Web)
  Future<({Uint8List bytes, String base64Uri, JournalLocationData? coords, String sqlTs, String displayTs})?>
      _pickAndWatermarkPhoto({
    required ImageSource source,
    required String activityDate,
    required String activityTitle,
  }) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 85,
    );
    if (picked == null) return null;

    final rawBytes = await picked.readAsBytes();
    final now = DateTime.now();
    DateTime watermarkDate = now;
    final parts = activityDate.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y != null && m != null && d != null) {
        watermarkDate = DateTime(y, m, d, now.hour, now.minute, now.second);
      }
    }

    final gpsRes = await JournalPhotoWatermarkService.captureGPS();
    final extraName = (_selectedExtra?['name'] ?? 'Ekstrakurikuler').toString();
    final titleClean = activityTitle.trim().isNotEmpty ? activityTitle.trim() : 'Latihan Ekstrakurikuler';

    final watermarked = await JournalPhotoWatermarkService.applyWatermarkToPhoto(
      rawBytes: rawBytes,
      teacherFormattedName: _formattedAdvisorName,
      subjectClassInfo: '$extraName • $titleClean',
      captureDateTime: watermarkDate,
      coords: gpsRes.data,
      schoolInfo: _schoolInfo,
    );

    return (
      bytes: watermarked,
      base64Uri: 'data:image/png;base64,${base64Encode(watermarked)}',
      coords: gpsRes.data,
      sqlTs: JournalPhotoWatermarkService.formatSqlTimestamp(watermarkDate),
      displayTs: JournalPhotoWatermarkService.formatDisplayTimestamp(watermarkDate),
    );
  }

  // ===========================================================================
  // MODAL 1: TAMBAH PESERTA LANGSUNG OLEH PEMBINA (PERSIS WEB)
  // ===========================================================================
  Future<void> _openAddMemberModal() async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);

    bool isLoadingStudents = _allSchoolStudents.isEmpty;
    bool didLoad = false;
    bool isSubmitting = false;
    String searchQ = '';
    String gradeFilter = 'all';
    Map<String, dynamic>? selectedStudent;
    String selectedRole = 'Anggota';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!didLoad && _allSchoolStudents.isEmpty) {
            didLoad = true;
            Future(() async {
              try {
                final res = await ApiService.get(ApiEndpoints.allStudentsList);
                if (res.statusCode == 200) {
                  final decoded = jsonDecode(res.body);
                  if (decoded is List) {
                    _allSchoolStudents = decoded.whereType<Map<String, dynamic>>().toList();
                  }
                }
              } catch (_) {}
              if (ctx.mounted) setModalState(() => isLoadingStudents = false);
            });
          }

          final existingIds = _members.map((m) => _asInt(m['student_id'])).toSet();
          final available = _allSchoolStudents.where((st) {
            final sid = _asInt(st['id']);
            if (existingIds.contains(sid)) return false;
            if (gradeFilter != 'all' && (st['grade'] ?? '').toString() != gradeFilter) return false;
            if (searchQ.trim().isNotEmpty) {
              final q = searchQ.toLowerCase().trim();
              final name = (st['name'] ?? '').toString().toLowerCase();
              final nis = (st['nis'] ?? st['studentId'] ?? '').toString().toLowerCase();
              final cls = (st['className'] ?? st['class_name'] ?? '').toString().toLowerCase();
              if (!name.contains(q) && !nis.contains(q) && !cls.contains(q)) return false;
            }
            return true;
          }).take(50).toList();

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
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFFECFDF5),
                      border: Border(bottom: BorderSide(color: Color(0xFFA7F3D0))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Tambah Peserta Ekstrakurikuler',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
                              ),
                              Text(
                                (extra['name'] ?? '').toString(),
                                style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF047857), fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
                          icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),

                  // Filter Pencarian + Tingkat
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 6,
                          child: TextField(
                            onChanged: (v) => setModalState(() => searchQ = v),
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                            decoration: InputDecoration(
                              hintText: 'Cari nama, NIS, atau kelas...',
                              hintStyle: const TextStyle(fontSize: 11.5),
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              filled: true,
                              fillColor: const Color(0xFFF3F5F9),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 4,
                          child: DropdownButtonFormField<String>(
                            initialValue: gradeFilter,
                            isExpanded: true,
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: const Color(0xFFF3F5F9),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'all', child: Text('Semua', style: TextStyle(fontSize: 11.5))),
                              DropdownMenuItem(value: '10', child: Text('Kelas X', style: TextStyle(fontSize: 11.5))),
                              DropdownMenuItem(value: '11', child: Text('Kelas XI', style: TextStyle(fontSize: 11.5))),
                              DropdownMenuItem(value: '12', child: Text('Kelas XII', style: TextStyle(fontSize: 11.5))),
                            ],
                            onChanged: (v) => setModalState(() => gradeFilter = v ?? 'all'),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // List Siswa Tersedia
                  Flexible(
                    child: isLoadingStudents
                        ? const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                        : available.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(28),
                                child: Text(
                                  'Tidak ada siswa yang ditemukan atau semua siswa sudah terdaftar.',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                shrinkWrap: true,
                                itemCount: available.length,
                                separatorBuilder: (_, __) => const Divider(height: 1),
                                itemBuilder: (_, idx) {
                                  final st = available[idx];
                                  final isSel = selectedStudent != null && _asInt(selectedStudent!['id']) == _asInt(st['id']);
                                  final cls = (st['className'] ?? st['class_name'] ?? 'Tingkat ${st['grade'] ?? '-'}').toString();
                                  final nis = (st['nis'] ?? st['studentId'] ?? '-').toString();

                                  return InkWell(
                                    onTap: () => setModalState(() => selectedStudent = st),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                      decoration: BoxDecoration(
                                        color: isSel ? const Color(0xFFECFDF5) : Colors.transparent,
                                        borderRadius: BorderRadius.circular(10),
                                        border: isSel ? Border.all(color: const Color(0xFF34D399)) : null,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  (st['name'] ?? '-').toString(),
                                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
                                                ),
                                                Text(
                                                  'NIS: $nis • Kelas: $cls',
                                                  style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (isSel)
                                            const CircleAvatar(
                                              radius: 10,
                                              backgroundColor: AppColors.success,
                                              child: Icon(Icons.check, size: 13, color: Colors.white),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                  ),

                  // Footer: Pilih Jabatan + Simpan
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF9FAFB),
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Text('Jabatan:', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: selectedRole,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                items: _memberRoles
                                    .map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => selectedRole = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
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
                                onPressed: (selectedStudent == null || isSubmitting)
                                    ? null
                                    : () async {
                                        setModalState(() => isSubmitting = true);
                                        try {
                                          final res = await ApiService.post(ApiEndpoints.extraMembers(extraId), {
                                            'student_id': _asInt(selectedStudent!['id']),
                                            'role': selectedRole,
                                            'status': 'approved',
                                            'notes': 'Didaftarkan langsung oleh Pembina',
                                          });
                                          if (!ctx.mounted) return;
                                          if (res.statusCode == 200 || res.statusCode == 201) {
                                            Navigator.pop(ctx, true);
                                          } else {
                                            final err = jsonDecode(res.body);
                                            _showSnack(err['error']?.toString() ?? 'Gagal mendaftarkan peserta.', isError: true);
                                            setModalState(() => isSubmitting = false);
                                          }
                                        } catch (e) {
                                          if (!ctx.mounted) return;
                                          _showSnack('Gagal menghubungi server: $e', isError: true);
                                          setModalState(() => isSubmitting = false);
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.success,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: isSubmitting
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                    : const Icon(Icons.person_add_alt_1_rounded, size: 16),
                                label: Text(
                                  isSubmitting ? 'Menambahkan...' : 'Daftarkan Siswa',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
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

    if (saved == true) {
      await _loadExtraDetails(extraId);
      _showSnack('Peserta berhasil didaftarkan ke ekstrakurikuler!');
    }
  }

  // ===========================================================================
  // MODAL 2: UBAH JABATAN ANGGOTA (PERSIS WEB)
  // ===========================================================================
  Future<void> _openEditRoleModal(Map<String, dynamic> member) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final memberId = _asInt(member['id']);
    final currentRole = (member['role'] ?? member['member_role'] ?? 'Anggota').toString();
    String selectedRole = currentRole;
    bool isSaving = false;

    final roleItems = List<String>.from(_memberRoles);
    if (!roleItems.contains(selectedRole)) roleItems.add(selectedRole);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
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
                            Text('Ubah Jabatan Anggota', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
                            Text(
                              'Siswa: ${member['student_name'] ?? '-'}',
                              style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                        icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  Text('Pilih Jabatan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    isExpanded: true,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    ),
                    items: roleItems
                        .map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedRole = v);
                    },
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                        child: const Text('Batal'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                setModalState(() => isSaving = true);
                                try {
                                  final res = await ApiService.put(
                                    ApiEndpoints.extraMemberStatus(extraId, memberId),
                                    {'role': selectedRole},
                                  );
                                  if (!ctx.mounted) return;
                                  if (res.statusCode == 200) {
                                    Navigator.pop(ctx, true);
                                  } else {
                                    final err = jsonDecode(res.body);
                                    _showSnack(err['error']?.toString() ?? 'Gagal mengubah jabatan.', isError: true);
                                    setModalState(() => isSaving = false);
                                  }
                                } catch (e) {
                                  if (!ctx.mounted) return;
                                  _showSnack('Kesalahan jaringan: $e', isError: true);
                                  setModalState(() => isSaving = false);
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(isSaving ? 'Menyimpan...' : 'Simpan Jabatan', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (saved == true) {
      await _loadExtraDetails(extraId);
      _showSnack('Jabatan anggota berhasil diperbarui!');
    }
  }

  // Approve / Reject Ajuan Siswa dengan konfirmasi (Persis Web)
  Future<void> _handleApproveReject(Map<String, dynamic> member, String statusVal) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final memberId = _asInt(member['id']);
    final isApprove = statusVal == 'approved';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(isApprove ? 'Setujui Ajuan Siswa?' : 'Tolak Ajuan Siswa?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text(
          isApprove
              ? '${member['student_name']} akan resmi terdaftar sebagai anggota aktif ekstrakurikuler ini.'
              : 'Ajuan ${member['student_name']} akan ditolak dari keanggotaan ekstrakurikuler.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: isApprove ? AppColors.success : AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isApprove ? 'Ya, Setujui' : 'Ya, Tolak', style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final res = await ApiService.put(ApiEndpoints.extraMemberStatus(extraId, memberId), {'status': statusVal});
      if (res.statusCode == 200) {
        await _loadExtraDetails(extraId);
        _showSnack(isApprove ? 'Ajuan anggota disetujui!' : 'Ajuan anggota ditolak.');
      } else {
        _showSnack('Gagal memproses ajuan.', isError: true);
      }
    } catch (e) {
      _showSnack('Kesalahan jaringan: $e', isError: true);
    }
  }

  // Hapus Anggota dari Ekskul (Persis Web)
  Future<void> _handleRemoveMember(Map<String, dynamic> member) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final memberId = _asInt(member['id']);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Hapus ${member['student_name']}?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: const Text('Siswa ini akan dihapus dari daftar keanggotaan ekstrakurikuler ini.'),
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
      final res = await ApiService.delete(ApiEndpoints.extraMemberStatus(extraId, memberId));
      if (res.statusCode == 200) {
        await _loadExtraDetails(extraId);
        _showSnack('Anggota berhasil dihapus dari ekstrakurikuler.');
      } else {
        _showSnack('Gagal menghapus anggota.', isError: true);
      }
    } catch (e) {
      _showSnack('Kesalahan jaringan: $e', isError: true);
    }
  }

  // ===========================================================================
  // MODAL 3: TAMBAH / EDIT PROGRAM KERJA (PERSIS WEB — 4 FIELD RESMI)
  // ===========================================================================
  Future<void> _openProgramModal({Map<String, dynamic>? editingProgram}) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final isEdit = editingProgram != null;

    final nameCtrl = TextEditingController(text: (editingProgram?['name'] ?? '').toString());
    final objCtrl = TextEditingController(text: (editingProgram?['objective'] ?? '').toString());
    final targetCtrl = TextEditingController(text: (editingProgram?['target_date'] ?? '').toString());
    final notesCtrl = TextEditingController(text: (editingProgram?['notes'] ?? '').toString());
    bool isSubmitting = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 500,
              maxHeight: MediaQuery.of(ctx).size.height * 0.85,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFEFF6FF),
                    border: Border(bottom: BorderSide(color: Color(0xFFBFDBFE))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          isEdit ? 'Edit Program Kerja' : 'Tambah Program Kerja Baru',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
                        ),
                      ),
                      IconButton(
                        onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
                        icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Nama Program Kerja *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        TextField(
                          controller: nameCtrl,
                          style: GoogleFonts.plusJakartaSans(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Contoh: Latihan Gabungan & Pelantikan Tingkat Bantara...',
                            hintStyle: const TextStyle(fontSize: 11.5),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          ),
                        ),
                        const SizedBox(height: 12),

                        Text('Tujuan & Sasaran Kegiatan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        TextField(
                          controller: objCtrl,
                          maxLines: 3,
                          style: GoogleFonts.plusJakartaSans(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Uraikan target, sasaran, atau kompetensi yang diharapkan...',
                            hintStyle: const TextStyle(fontSize: 11.5),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                        ),
                        const SizedBox(height: 12),

                        Text('Target Waktu Pelaksanaan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        TextField(
                          controller: targetCtrl,
                          style: GoogleFonts.plusJakartaSans(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Contoh: Oktober 2026 / Minggu ke-2',
                            hintStyle: const TextStyle(fontSize: 11.5),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          ),
                        ),
                        const SizedBox(height: 12),

                        Text('Keterangan Tambahan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        TextField(
                          controller: notesCtrl,
                          style: GoogleFonts.plusJakartaSans(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Contoh: Menunggu persetujuan sarana prasarana...',
                            hintStyle: const TextStyle(fontSize: 11.5),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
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
                          onPressed: isSubmitting
                              ? null
                              : () async {
                                  if (nameCtrl.text.trim().isEmpty) {
                                    _showSnack('Nama program kerja wajib diisi.', isError: true);
                                    return;
                                  }
                                  setModalState(() => isSubmitting = true);
                                  try {
                                    final payload = {
                                      'name': nameCtrl.text.trim(),
                                      'objective': objCtrl.text.trim(),
                                      'target_date': targetCtrl.text.trim(),
                                      'notes': notesCtrl.text.trim(),
                                      'created_by_teacher_id': int.tryParse(_teacherId) ?? _teacherId,
                                    };
                                    final res = isEdit
                                        ? await ApiService.put(
                                            ApiEndpoints.extraProgramById(extraId, _asInt(editingProgram['id'])),
                                            payload,
                                          )
                                        : await ApiService.post(ApiEndpoints.extraProgramsSubmit(extraId), payload);
                                    if (!ctx.mounted) return;
                                    if (res.statusCode == 200 || res.statusCode == 201) {
                                      Navigator.pop(ctx, true);
                                    } else {
                                      final err = jsonDecode(res.body);
                                      _showSnack(err['error']?.toString() ?? 'Gagal menyimpan program kerja.', isError: true);
                                      setModalState(() => isSubmitting = false);
                                    }
                                  } catch (e) {
                                    if (!ctx.mounted) return;
                                    _showSnack('Kesalahan jaringan: $e', isError: true);
                                    setModalState(() => isSubmitting = false);
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: isSubmitting
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                              : const Icon(Icons.save_rounded, size: 16),
                          label: Text(
                            isSubmitting ? 'Menyimpan...' : 'Simpan Program Kerja',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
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

    nameCtrl.dispose();
    objCtrl.dispose();
    targetCtrl.dispose();
    notesCtrl.dispose();

    if (saved == true) {
      await _loadExtraDetails(extraId);
      _showSnack(isEdit ? 'Program kerja berhasil diperbarui!' : 'Program kerja berhasil ditambahkan!');
    }
  }

  Future<void> _handleDeleteProgram(Map<String, dynamic> prog) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final progId = _asInt(prog['id']);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Hapus Program Kerja?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text('Program "${prog['name'] ?? '-'}" akan dihapus permanen.'),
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
      final res = await ApiService.delete(ApiEndpoints.extraProgramById(extraId, progId));
      if (res.statusCode == 200) {
        await _loadExtraDetails(extraId);
        _showSnack('Program kerja berhasil dihapus.');
      } else {
        _showSnack('Gagal menghapus program kerja.', isError: true);
      }
    } catch (e) {
      _showSnack('Kesalahan jaringan: $e', isError: true);
    }
  }

  // ===========================================================================
  // MODAL 4: TAMBAH / EDIT JURNAL KEGIATAN + FOTO WATERMARK GPS (PERSIS WEB)
  // ===========================================================================
  Future<void> _openActivityModal({Map<String, dynamic>? editingActivity}) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final isEdit = editingActivity != null;

    final schedParts = (extra['schedule_time'] ?? '').toString().split('-');
    final defaultStart = schedParts.isNotEmpty && schedParts[0].trim().isNotEmpty ? schedParts[0].trim() : '15:00';
    final defaultEnd = schedParts.length > 1 && schedParts[1].trim().isNotEmpty ? schedParts[1].trim() : '17:00';

    final titleCtrl = TextEditingController(text: (editingActivity?['title'] ?? '').toString());
    final locCtrl = TextEditingController(text: (editingActivity?['location'] ?? extra['location'] ?? '').toString());
    final descCtrl = TextEditingController(text: (editingActivity?['description'] ?? '').toString());
    final evalCtrl = TextEditingController(text: (editingActivity?['evaluation'] ?? '').toString());

    String actDate = (editingActivity?['activity_date'] ?? '').toString().isNotEmpty
        ? editingActivity!['activity_date'].toString()
        : _todayIso();
    String startTime = (editingActivity?['start_time'] ?? '').toString().isNotEmpty
        ? editingActivity!['start_time'].toString()
        : defaultStart;
    String endTime = (editingActivity?['end_time'] ?? '').toString().isNotEmpty
        ? editingActivity!['end_time'].toString()
        : defaultEnd;

    String photoUrl = (editingActivity?['photo_url'] ?? editingActivity?['documentation_url'] ?? '').toString();
    String photoBase64 = '';
    Uint8List? photoBytes;
    double? lat = editingActivity?['latitude'] != null ? _asDouble(editingActivity!['latitude']) : null;
    double? lng = editingActivity?['longitude'] != null ? _asDouble(editingActivity!['longitude']) : null;
    int? acc = editingActivity?['location_accuracy'] != null ? _asInt(editingActivity!['location_accuracy']) : null;
    String locAddress = (editingActivity?['location_address'] ?? '').toString();
    String capturedAt = (editingActivity?['captured_at'] ?? '').toString();

    bool isProcessingPhoto = false;
    bool isSubmitting = false;

    String fmtTimeOfDay(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    TimeOfDay parseTime(String s, TimeOfDay fallback) {
      final p = s.split(':');
      if (p.length >= 2) {
        final h = int.tryParse(p[0].trim());
        final m = int.tryParse(p[1].trim());
        if (h != null && m != null) return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
      }
      return fallback;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> captureFormPhoto(ImageSource source) async {
            setModalState(() => isProcessingPhoto = true);
            try {
              final result = await _pickAndWatermarkPhoto(
                source: source,
                activityDate: actDate,
                activityTitle: titleCtrl.text.trim(),
              );
              if (result != null && ctx.mounted) {
                setModalState(() {
                  photoBytes = result.bytes;
                  photoBase64 = result.base64Uri;
                  lat = result.coords?.latitude;
                  lng = result.coords?.longitude;
                  acc = result.coords?.accuracy;
                  locAddress = result.coords?.address ?? '';
                  capturedAt = result.sqlTs;
                });
                _showSnack('Foto kegiatan berhasil diberi tag lokasi & waktu!');
              }
            } catch (e) {
              _showSnack('Gagal memproses foto: $e', isError: true);
            } finally {
              if (ctx.mounted) setModalState(() => isProcessingPhoto = false);
            }
          }

          final hasPhoto = photoBytes != null || photoUrl.trim().isNotEmpty;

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
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFAF5FF),
                      border: Border(bottom: BorderSide(color: Color(0xFFD3DCEB))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            isEdit ? 'Edit Jurnal Latihan' : 'Catat Pertemuan Baru',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
                          ),
                        ),
                        IconButton(
                          onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
                          icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),

                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Materi / Topik Latihan *', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: titleCtrl,
                            style: GoogleFonts.plusJakartaSans(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Contoh: Pendalaman Sandi Morse & Pertolongan Pertama...',
                              hintStyle: const TextStyle(fontSize: 11.5),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Baris 3 kolom: Tanggal, Mulai, Selesai
                          Row(
                            children: [
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Tanggal', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 5),
                                    InkWell(
                                      onTap: () async {
                                        final picked = await showDatePicker(
                                          context: ctx,
                                          initialDate: DateTime.tryParse(actDate) ?? DateTime.now(),
                                          firstDate: DateTime(2020),
                                          lastDate: DateTime(2035),
                                        );
                                        if (picked != null) {
                                          String pad(int n) => n.toString().padLeft(2, '0');
                                          setModalState(() => actDate = '${picked.year}-${pad(picked.month)}-${pad(picked.day)}');
                                        }
                                      },
                                      child: InputDecorator(
                                        decoration: InputDecoration(
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                        child: Text(actDate, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Mulai', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 5),
                                    InkWell(
                                      onTap: () async {
                                        final picked = await showTimePicker(
                                          context: ctx,
                                          initialTime: parseTime(startTime, const TimeOfDay(hour: 15, minute: 0)),
                                        );
                                        if (picked != null) setModalState(() => startTime = fmtTimeOfDay(picked));
                                      },
                                      child: InputDecorator(
                                        decoration: InputDecoration(
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                        child: Text(startTime, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Selesai', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 5),
                                    InkWell(
                                      onTap: () async {
                                        final picked = await showTimePicker(
                                          context: ctx,
                                          initialTime: parseTime(endTime, const TimeOfDay(hour: 17, minute: 0)),
                                        );
                                        if (picked != null) setModalState(() => endTime = fmtTimeOfDay(picked));
                                      },
                                      child: InputDecorator(
                                        decoration: InputDecoration(
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                        child: Text(endTime, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          Text('Tempat / Lokasi', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: locCtrl,
                            style: GoogleFonts.plusJakartaSans(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Contoh: Lapangan Utama / Ruang UKS...',
                              hintStyle: const TextStyle(fontSize: 11.5),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            ),
                          ),
                          const SizedBox(height: 12),

                          Text('Uraian / Pelaksanaan Kegiatan', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: descCtrl,
                            maxLines: 3,
                            style: GoogleFonts.plusJakartaSans(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Catat rangkuman jalannya kegiatan latihan...',
                              hintStyle: const TextStyle(fontSize: 11.5),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                          const SizedBox(height: 12),

                          Text('Evaluasi / Catatan Pembina', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: evalCtrl,
                            maxLines: 2,
                            style: GoogleFonts.plusJakartaSans(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Catat evaluasi penguasaan materi, kedisiplinan, atau kendala...',
                              hintStyle: const TextStyle(fontSize: 11.5),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Foto Bukti Kegiatan (Tag Lokasi & Waktu Watermark — Persis Web)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Foto Bukti Kegiatan (Tag Lokasi & Waktu)',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (hasPhoto)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: const Color(0xFFA7F3D0)),
                                  ),
                                  child: const Text(
                                    'Terlampir',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF047857)),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          if (isProcessingPhoto)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFBFDBFE)),
                              ),
                              child: Column(
                                children: [
                                  const CircularProgressIndicator(strokeWidth: 2.5),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Mengambil GPS & membubuhkan watermark lokasi...',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                                  ),
                                ],
                              ),
                            )
                          else if (hasPhoto)
                            Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppColors.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  SizedBox(
                                    height: 175,
                                    width: double.infinity,
                                    child: photoBytes != null
                                        ? Image.memory(photoBytes!, fit: BoxFit.contain)
                                        : Image.network(
                                            ApiEndpoints.resolveMediaUrl(photoUrl),
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) => const Center(
                                              child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 40),
                                            ),
                                          ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    color: const Color(0xFF1E293B),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Icon(Icons.location_on_rounded, size: 13, color: Color(0xFFF87171)),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                locAddress.isNotEmpty
                                                    ? locAddress
                                                    : (lat != null && lng != null ? '${lat!.toStringAsFixed(5)}, ${lng!.toStringAsFixed(5)}' : 'Lokasi tersimpan'),
                                                style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: const Color(0xFF38BDF8)),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (capturedAt.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'Waktu: $capturedAt',
                                            style: GoogleFonts.jetBrainsMono(fontSize: 9.5, color: Colors.white70),
                                          ),
                                        ],
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                onPressed: () => captureFormPhoto(ImageSource.camera),
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: Colors.white,
                                                  side: const BorderSide(color: Colors.white30),
                                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                                ),
                                                icon: const Icon(Icons.camera_alt_rounded, size: 14),
                                                label: const Text('Kamera', style: TextStyle(fontSize: 11)),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                onPressed: () => captureFormPhoto(ImageSource.gallery),
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: Colors.white,
                                                  side: const BorderSide(color: Colors.white30),
                                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                                ),
                                                icon: const Icon(Icons.photo_library_rounded, size: 14),
                                                label: const Text('Galeri', style: TextStyle(fontSize: 11)),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            IconButton(
                                              onPressed: () => setModalState(() {
                                                photoBytes = null;
                                                photoBase64 = '';
                                                photoUrl = '';
                                                lat = null;
                                                lng = null;
                                                acc = null;
                                                locAddress = '';
                                                capturedAt = '';
                                              }),
                                              style: IconButton.styleFrom(backgroundColor: Colors.red.shade700),
                                              icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Colors.white),
                                              tooltip: 'Hapus Foto',
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F5F9),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Column(
                                children: [
                                  const Icon(Icons.camera_alt_outlined, size: 28, color: AppColors.primary),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Unggah Foto Dokumentasi Latihan',
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Otomatis dibubuhi watermark timestamp, nama pembina, ekstrakurikuler, koordinat GPS & peta lokasi.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textSecondary),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: () => captureFormPhoto(ImageSource.camera),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.primary,
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(vertical: 9),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                          ),
                                          icon: const Icon(Icons.camera_alt_rounded, size: 15),
                                          label: const Text('Buka Kamera', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: () => captureFormPhoto(ImageSource.gallery),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: AppColors.textPrimary,
                                            backgroundColor: Colors.white,
                                            side: const BorderSide(color: AppColors.border),
                                            padding: const EdgeInsets.symmetric(vertical: 9),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                          ),
                                          icon: const Icon(Icons.upload_rounded, size: 15),
                                          label: const Text('Galeri', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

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
                            onPressed: (isSubmitting || isProcessingPhoto)
                                ? null
                                : () async {
                                    if (titleCtrl.text.trim().isEmpty) {
                                      _showSnack('Materi / topik kegiatan latihan wajib diisi.', isError: true);
                                      return;
                                    }
                                    setModalState(() => isSubmitting = true);
                                    try {
                                      final payload = <String, dynamic>{
                                        'activity_date': actDate,
                                        'start_time': startTime,
                                        'end_time': endTime,
                                        'location': locCtrl.text.trim(),
                                        'title': titleCtrl.text.trim(),
                                        'description': descCtrl.text.trim(),
                                        'evaluation': evalCtrl.text.trim(),
                                        'advisor_id': int.tryParse(_teacherId) ?? _teacherId,
                                        'photo_url': photoUrl,
                                        'documentation_url': photoUrl,
                                        if (photoBase64.isNotEmpty) 'photo_base64': photoBase64,
                                        'latitude': lat,
                                        'longitude': lng,
                                        'location_accuracy': acc,
                                        'location_address': locAddress,
                                        'captured_at': capturedAt.isNotEmpty ? capturedAt : null,
                                      };
                                      final res = isEdit
                                          ? await ApiService.put(
                                              ApiEndpoints.extraActivityById(extraId, _asInt(editingActivity['id'])),
                                              payload,
                                            )
                                          : await ApiService.post(ApiEndpoints.extraActivitiesSubmit(extraId), payload);
                                      if (!ctx.mounted) return;
                                      if (res.statusCode == 200 || res.statusCode == 201) {
                                        Navigator.pop(ctx, true);
                                      } else {
                                        final err = jsonDecode(res.body);
                                        _showSnack(err['error']?.toString() ?? 'Gagal menyimpan jurnal latihan.', isError: true);
                                        setModalState(() => isSubmitting = false);
                                      }
                                    } catch (e) {
                                      if (!ctx.mounted) return;
                                      _showSnack('Kesalahan jaringan: $e', isError: true);
                                      setModalState(() => isSubmitting = false);
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: isSubmitting
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Icon(Icons.save_rounded, size: 16),
                            label: Text(
                              isSubmitting ? 'Menyimpan...' : 'Simpan Jurnal Latihan',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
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
      ),
    );

    titleCtrl.dispose();
    locCtrl.dispose();
    descCtrl.dispose();
    evalCtrl.dispose();

    if (saved == true) {
      await _loadExtraDetails(extraId);
      _showSnack(isEdit ? 'Jurnal kegiatan berhasil diperbarui!' : 'Jurnal kegiatan latihan berhasil disimpan!');
    }
  }

  Future<void> _handleDeleteActivity(Map<String, dynamic> act) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final actId = _asInt(act['id']);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Hapus Jurnal Kegiatan?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text('Sesi "${act['title'] ?? '-'}" pada ${act['activity_date'] ?? '-'} beserta data presensinya akan dihapus.'),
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
      final res = await ApiService.delete(ApiEndpoints.extraActivityById(extraId, actId));
      if (res.statusCode == 200) {
        await _loadExtraDetails(extraId);
        _showSnack('Jurnal kegiatan berhasil dihapus.');
      } else {
        _showSnack('Gagal menghapus jurnal kegiatan.', isError: true);
      }
    } catch (e) {
      _showSnack('Kesalahan jaringan: $e', isError: true);
    }
  }

  // ===========================================================================
  // MODAL 5: INPUT PRESENSI PERTEMUAN (HADIR / IZIN / SAKIT / ALPA — PERSIS WEB)
  // ===========================================================================
  Future<void> _openAttendanceModal(Map<String, dynamic> act) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final actId = _asInt(act['id']);

    List<Map<String, dynamic>> attendanceList = [];
    bool isLoadingAtt = true;
    bool didLoad = false;
    bool isSaving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!didLoad) {
            didLoad = true;
            Future(() async {
              try {
                final res = await ApiService.get(ApiEndpoints.extraActivityAttendance(extraId, actId));
                if (res.statusCode == 200) {
                  final decoded = jsonDecode(res.body);
                  if (decoded is List) {
                    attendanceList = decoded.whereType<Map<String, dynamic>>().map((item) => {
                          'member_id': item['member_id'],
                          'student_id': item['student_id'],
                          'student_name': (item['student_name'] ?? 'Siswa').toString(),
                          'nis': (item['nis'] ?? '-').toString(),
                          'class_name': (item['class_name'] ?? 'Kelas').toString(),
                          'role': (item['role'] ?? item['member_role'] ?? 'Anggota').toString(),
                          'status': (item['status'] ?? 'Hadir').toString(),
                          'notes': (item['notes'] ?? '').toString(),
                        }).toList();
                  }
                }
              } catch (_) {}
              if (ctx.mounted) setModalState(() => isLoadingAtt = false);
            });
          }

          void setAll(String statusVal) {
            setModalState(() {
              for (final item in attendanceList) {
                item['status'] = statusVal;
              }
            });
          }

          return Dialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 540,
                maxHeight: MediaQuery.of(ctx).size.height * 0.88,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFFECFDF5),
                      border: Border(bottom: BorderSide(color: Color(0xFFA7F3D0))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Presensi: ${act['title'] ?? '-'}',
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.textPrimary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                'Tanggal: ${act['activity_date'] ?? '-'} • ${extra['name'] ?? ''}',
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF047857)),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
                          icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),

                  // Bar Aksi Cepat
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF3F5F9),
                      border: Border(bottom: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'Total ${attendanceList.length} Anggota',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: attendanceList.isEmpty ? null : () => setAll('Hadir'),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(color: const Color(0xFFD1FAE5), borderRadius: BorderRadius.circular(8)),
                            child: const Text('Set Semua Hadir', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF065F46))),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: attendanceList.isEmpty ? null : () => setAll('Izin'),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(color: const Color(0xFFDBEAFE), borderRadius: BorderRadius.circular(8)),
                            child: const Text('Set Izin', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF1A2B4C))),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // List Anggota + 4 Tombol Status
                  Flexible(
                    child: isLoadingAtt
                        ? const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
                        : attendanceList.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(32),
                                child: Text(
                                  'Belum ada anggota aktif terdaftar pada ekstrakurikuler ini.',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(14),
                                shrinkWrap: true,
                                itemCount: attendanceList.length,
                                separatorBuilder: (_, __) => const Divider(height: 16),
                                itemBuilder: (_, idx) {
                                  final item = attendanceList[idx];
                                  final curStatus = item['status'].toString();
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${idx + 1}. ${item['student_name']}',
                                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(6)),
                                            child: Text(item['class_name'].toString(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        'NIS: ${item['nis']} • ${item['role']}',
                                        style: GoogleFonts.jetBrainsMono(fontSize: 10, color: AppColors.textMuted),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: ['Hadir', 'Izin', 'Sakit', 'Alpa'].map((st) {
                                          final isSel = curStatus == st;
                                          final activeColor = st == 'Hadir'
                                              ? AppColors.success
                                              : (st == 'Izin'
                                                  ? AppColors.primary
                                                  : (st == 'Sakit' ? const Color(0xFFD97706) : AppColors.danger));
                                          return Expanded(
                                            child: Padding(
                                              padding: EdgeInsets.only(right: st == 'Alpa' ? 0 : 6),
                                              child: InkWell(
                                                onTap: () => setModalState(() => item['status'] = st),
                                                borderRadius: BorderRadius.circular(8),
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(vertical: 7),
                                                  alignment: Alignment.center,
                                                  decoration: BoxDecoration(
                                                    color: isSel ? activeColor : const Color(0xFFF1F5F9),
                                                    borderRadius: BorderRadius.circular(8),
                                                  ),
                                                  child: Text(
                                                    st,
                                                    style: GoogleFonts.plusJakartaSans(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.bold,
                                                      color: isSel ? Colors.white : AppColors.textSecondary,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ],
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
                      children: [
                        OutlinedButton(
                          onPressed: isSaving ? null : () => Navigator.pop(ctx, false),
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
                            onPressed: (isSaving || attendanceList.isEmpty)
                                ? null
                                : () async {
                                    setModalState(() => isSaving = true);
                                    try {
                                      final res = await ApiService.post(
                                        ApiEndpoints.extraActivityAttendance(extraId, actId),
                                        {'attendances': attendanceList},
                                      );
                                      if (!ctx.mounted) return;
                                      if (res.statusCode == 200) {
                                        Navigator.pop(ctx, true);
                                      } else {
                                        final err = jsonDecode(res.body);
                                        _showSnack(err['error']?.toString() ?? 'Gagal menyimpan presensi.', isError: true);
                                        setModalState(() => isSaving = false);
                                      }
                                    } catch (e) {
                                      if (!ctx.mounted) return;
                                      _showSnack('Kesalahan jaringan: $e', isError: true);
                                      setModalState(() => isSaving = false);
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.success,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: isSaving
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Icon(Icons.check_rounded, size: 16),
                            label: Text(
                              isSaving ? 'Menyimpan...' : 'Simpan Presensi',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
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
      ),
    );

    if (saved == true) {
      await _loadExtraDetails(extraId);
      _showSnack('Presensi peserta latihan berhasil disimpan!');
    }
  }

  // ===========================================================================
  // MODAL 6: PRATINJAU & UPLOAD FOTO WATERMARK LANGSUNG PER SESI (PERSIS WEB)
  // ===========================================================================
  Future<void> _openActivityPhotoModal(Map<String, dynamic> act) async {
    final extra = _selectedExtra;
    if (extra == null) return;
    final extraId = _asInt(extra['id']);
    final actId = _asInt(act['id']);

    String currentUrl = (act['photo_url'] ?? act['documentation_url'] ?? '').toString();
    Uint8List? newBytes;
    String newBase64 = '';
    JournalLocationData? newCoords;
    String displayTs = (act['captured_at'] ?? act['activity_date'] ?? '').toString();
    String sqlTs = '';
    bool isProcessing = false;
    bool isSavingPhoto = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> pickPhoto(ImageSource source) async {
            setModalState(() => isProcessing = true);
            try {
              final res = await _pickAndWatermarkPhoto(
                source: source,
                activityDate: (act['activity_date'] ?? _todayIso()).toString(),
                activityTitle: (act['title'] ?? '').toString(),
              );
              if (res != null && ctx.mounted) {
                setModalState(() {
                  newBytes = res.bytes;
                  newBase64 = res.base64Uri;
                  newCoords = res.coords;
                  displayTs = res.displayTs;
                  sqlTs = res.sqlTs;
                });
              }
            } catch (e) {
              _showSnack('Gagal memproses foto: $e', isError: true);
            } finally {
              if (ctx.mounted) setModalState(() => isProcessing = false);
            }
          }

          final hasAny = newBytes != null || currentUrl.trim().isNotEmpty;
          final addressText = newCoords?.address ?? (act['location_address'] ?? '').toString();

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
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF3F5F9),
                      border: Border(bottom: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.camera_alt_rounded, size: 19, color: AppColors.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Foto Dokumentasi Kegiatan', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5)),
                              Text(
                                (act['title'] ?? 'Latihan Ekstrakurikuler').toString(),
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: isSavingPhoto ? null : () => Navigator.pop(ctx, false),
                          icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),

                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          if (isProcessing)
                            const Padding(
                              padding: EdgeInsets.all(36),
                              child: Column(
                                children: [
                                  CircularProgressIndicator(),
                                  SizedBox(height: 12),
                                  Text('Mengambil koordinat GPS & menerapkan watermark...', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                                ],
                              ),
                            )
                          else
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                width: double.infinity,
                                constraints: const BoxConstraints(minHeight: 200, maxHeight: 320),
                                color: const Color(0xFF0F172A),
                                alignment: Alignment.center,
                                child: hasAny
                                    ? InteractiveViewer(
                                        child: newBytes != null
                                            ? Image.memory(newBytes!, fit: BoxFit.contain)
                                            : Image.network(
                                                ApiEndpoints.resolveMediaUrl(currentUrl),
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 48),
                                              ),
                                      )
                                    : Padding(
                                        padding: const EdgeInsets.all(28),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.image_outlined, size: 42, color: Colors.white38),
                                            const SizedBox(height: 8),
                                            Text(
                                              'Belum ada foto dokumentasi.\nPilih Kamera atau Galeri di bawah.',
                                              textAlign: TextAlign.center,
                                              style: GoogleFonts.plusJakartaSans(fontSize: 12, color: Colors.white70),
                                            ),
                                          ],
                                        ),
                                      ),
                              ),
                            ),

                          if (hasAny && !isProcessing) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F5F9),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Icon(Icons.location_on_rounded, size: 15, color: AppColors.danger),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          addressText.isNotEmpty ? addressText : 'Lokasi tersimpan',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (displayTs.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text('Waktu: $displayTs', style: GoogleFonts.jetBrainsMono(fontSize: 10, color: AppColors.textMuted)),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF9FAFB),
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: (isProcessing || isSavingPhoto) ? null : () => pickPhoto(ImageSource.camera),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.textPrimary,
                                  backgroundColor: Colors.white,
                                  side: const BorderSide(color: AppColors.border),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.camera_alt_rounded, size: 15),
                                label: Text(newBase64.isNotEmpty ? 'Foto Ulang' : 'Buka Kamera', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: (isProcessing || isSavingPhoto) ? null : () => pickPhoto(ImageSource.gallery),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.textPrimary,
                                  backgroundColor: Colors.white,
                                  side: const BorderSide(color: AppColors.border),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.photo_library_rounded, size: 15),
                                label: const Text('Pilih Galeri', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ],
                        ),
                        if (newBase64.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: isSavingPhoto
                                  ? null
                                  : () async {
                                      setModalState(() => isSavingPhoto = true);
                                      try {
                                        final res = await ApiService.post(ApiEndpoints.extraActivityPhoto(extraId, actId), {
                                          'photo_base64': newBase64,
                                          'latitude': newCoords?.latitude,
                                          'longitude': newCoords?.longitude,
                                          'location_accuracy': newCoords?.accuracy,
                                          'location_address': newCoords?.address ?? '',
                                          if (sqlTs.isNotEmpty) 'captured_at': sqlTs,
                                        });
                                        if (!ctx.mounted) return;
                                        if (res.statusCode == 200) {
                                          Navigator.pop(ctx, true);
                                        } else {
                                          final err = jsonDecode(res.body);
                                          _showSnack(err['error']?.toString() ?? 'Gagal menyimpan foto.', isError: true);
                                          setModalState(() => isSavingPhoto = false);
                                        }
                                      } catch (e) {
                                        if (!ctx.mounted) return;
                                        _showSnack('Kesalahan jaringan: $e', isError: true);
                                        setModalState(() => isSavingPhoto = false);
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: isSavingPhoto
                                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                  : const Icon(Icons.save_rounded, size: 16),
                              label: Text(
                                isSavingPhoto ? 'Menyimpan...' : 'Simpan Foto Watermark',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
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

    if (saved == true) {
      await _loadExtraDetails(extraId);
      _showSnack('Dokumentasi kegiatan ber-watermark berhasil disimpan!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final extra = _selectedExtra;
    final extraName = (extra?['name'] ?? 'Ekstrakurikuler').toString();
    final extraCat = (extra?['category'] ?? '').toString().trim();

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
              'Ruang Pembina Ekskul',
              style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            Text(
              extra != null ? (extraCat.isNotEmpty ? '$extraName • $extraCat' : extraName) : 'Ekstrakurikuler',
              style: GoogleFonts.plusJakartaSans(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: _loadTeacherExtracurriculars,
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
                onPressed: _loadTeacherExtracurriculars,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                label: const Text('Coba Lagi', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    if (_extracurriculars.isEmpty || _selectedExtra == null) {
      return RefreshIndicator(
        onRefresh: _loadTeacherExtracurriculars,
        child: ListView(
          padding: const EdgeInsets.all(28),
          children: [
            const SizedBox(height: 48),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(16)),
                    child: const Icon(Icons.military_tech_rounded, size: 32, color: AppColors.primary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Belum Ditugaskan Sebagai Pembina Ekstrakurikuler',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Akun pendidik Anda saat ini belum terdaftar membina cabang ekstrakurikuler manapun di sistem sekolah.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Text(
                      'Jika Anda memiliki surat tugas pembina ekstrakurikuler, silakan hubungi Administrator atau Kesiswaan.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF92400E)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final extra = _selectedExtra!;
    final pendingCnt = _pendingMembers.length;

    return RefreshIndicator(
      onRefresh: _refreshCurrentExtra,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          // Selector Ekstra jika membina > 1 cabang (Persis Web)
          if (_extracurriculars.length > 1) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Text('Pilih Ekstra:', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _asInt(extra['id']),
                        isExpanded: true,
                        isDense: true,
                        items: _extracurriculars
                            .map((e) => DropdownMenuItem<int>(
                                  value: _asInt(e['id']),
                                  child: Text(
                                    '${e['name']} (${e['category'] ?? 'Umum'})',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (val) {
                          if (val != null && val != _selectedExtraId) {
                            setState(() => _selectedExtraId = val);
                            _loadExtraDetails(val);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // 1. 4 Kartu KPI Ringkas (2x2 Grid Compact — Persis Web, dapat diklik!)
          Row(
            children: [
              Expanded(
                child: _buildKpiCard(
                  title: 'ANGGOTA AKTIF',
                  value: '${_approvedMembers.length}',
                  unit: 'Siswa',
                  subtitle: 'Peserta ekstrakurikuler',
                  icon: Icons.groups_rounded,
                  color: const Color(0xFF059669),
                  bgColor: const Color(0xFFECFDF5),
                  onTap: () => setState(() {
                    _activeTab = 'members';
                    _memberSubTab = 'approved';
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildKpiCard(
                  title: 'AJUAN MASUK',
                  value: '$pendingCnt',
                  unit: 'Ajuan',
                  subtitle: pendingCnt > 0 ? 'Menunggu persetujuan' : 'Tidak ada antrean',
                  icon: Icons.person_add_alt_1_rounded,
                  color: pendingCnt > 0 ? AppColors.danger : AppColors.textSecondary,
                  bgColor: pendingCnt > 0 ? const Color(0xFFFFF1F2) : const Color(0xFFF1F5F9),
                  highlightBorder: pendingCnt > 0 ? const Color(0xFFFCA5A5) : null,
                  onTap: () => setState(() {
                    _activeTab = 'members';
                    _memberSubTab = 'pending';
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildKpiCard(
                  title: 'PROGRAM KERJA',
                  value: '${_programs.length}',
                  unit: 'Program',
                  subtitle: 'Agenda tahun ini',
                  icon: Icons.assignment_outlined,
                  color: AppColors.primary,
                  bgColor: const Color(0xFFEFF6FF),
                  onTap: () => setState(() => _activeTab = 'programs'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildKpiCard(
                  title: 'JURNAL LATIHAN',
                  value: '${_activities.length}',
                  unit: 'Pertemuan',
                  subtitle: 'Presensi & dokumentasi',
                  icon: Icons.menu_book_rounded,
                  color: const Color(0xFF1B3B6F),
                  bgColor: const Color(0xFFFAF5FF),
                  onTap: () => setState(() => _activeTab = 'activities'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 2. Tab Navigation (4 Tab Persis Web)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  _buildTabButton('members', 'Peserta (${_approvedMembers.length})', Icons.people_outline_rounded, badgeCount: pendingCnt),
                  _buildTabButton('programs', 'Program (${_programs.length})', Icons.assignment_outlined),
                  _buildTabButton('activities', 'Jurnal (${_activities.length})', Icons.menu_book_outlined),
                  _buildTabButton('recap', 'Rekap Hadir', Icons.fact_check_outlined),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (_isLoadingDetail)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_activeTab == 'members')
            _buildMembersSection()
          else if (_activeTab == 'programs')
            _buildProgramsSection()
          else if (_activeTab == 'activities')
            _buildActivitiesSection()
          else
            _buildRecapSection(),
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
    Color? highlightBorder,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: highlightBorder ?? AppColors.border),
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
                  child: Text(unit, style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textMuted), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(subtitle, style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppColors.textMuted), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _buildTabButton(String key, String label, IconData icon, {int badgeCount = 0}) {
    final isSel = _activeTab == key;
    return InkWell(
      onTap: () => setState(() => _activeTab = key),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSel ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: isSel ? AppColors.primary : AppColors.textSecondary),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isSel ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(10)),
                child: Text('$badgeCount', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: KELOLA PESERTA & AJUAN SISWA (PERSIS WEB)
  // ===========================================================================
  Widget _buildMembersSection() {
    final approvedCnt = _approvedMembers.length;
    final pendingCnt = _pendingMembers.length;
    final list = _filteredMembers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Sub-tab + Search + Tombol Tambah Peserta
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _memberSubTab = 'approved'),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _memberSubTab == 'approved' ? AppColors.primary : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Peserta Aktif ($approvedCnt)',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: _memberSubTab == 'approved' ? Colors.white : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _memberSubTab = 'pending'),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _memberSubTab == 'pending' ? const Color(0xFFD97706) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Ajuan Bergabung',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: _memberSubTab == 'pending' ? Colors.white : AppColors.textSecondary,
                              ),
                            ),
                            if (pendingCnt > 0) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: _memberSubTab == 'pending' ? Colors.white : const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$pendingCnt',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: _memberSubTab == 'pending' ? const Color(0xFFD97706) : AppColors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _memberSearchCtrl,
                      onChanged: (v) => setState(() => _memberSearch = v),
                      style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                      decoration: InputDecoration(
                        hintText: 'Cari siswa, NIS, kelas, atau jabatan...',
                        hintStyle: const TextStyle(fontSize: 11.5),
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        suffixIcon: _memberSearch.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 17),
                                onPressed: () {
                                  _memberSearchCtrl.clear();
                                  setState(() => _memberSearch = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: const Color(0xFFF3F5F9),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                      ),
                    ),
                  ),
                  if (_memberSubTab == 'approved') ...[
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _openAddMemberModal,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 15),
                      label: const Text('Tambah', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (list.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Text(
              _memberSubTab == 'approved'
                  ? 'Tidak ada peserta aktif yang sesuai.'
                  : 'Tidak ada ajuan bergabung baru dari siswa saat ini.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
            ),
          )
        else if (_memberSubTab == 'approved')
          ...list.asMap().entries.map((entry) => _buildApprovedMemberCard(entry.value, entry.key + 1))
        else
          ...list.map(_buildPendingMemberCard),
      ],
    );
  }

  Widget _buildApprovedMemberCard(Map<String, dynamic> m, int no) {
    final sName = (m['student_name'] ?? 'Siswa').toString();
    final nis = (m['nis'] ?? '-').toString();
    final cls = (m['class_name'] ?? 'Tingkat ${m['grade'] ?? '-'}').toString();
    final role = (m['role'] ?? m['member_role'] ?? 'Anggota').toString();
    final joined = (m['joined_at'] ?? '').toString().split('T').first;
    final photoUrl = ApiEndpoints.resolveMediaUrl(m['photo']?.toString());

    Color roleFg = const Color(0xFF047857);
    Color roleBg = const Color(0xFFECFDF5);
    Color roleBorder = const Color(0xFFA7F3D0);
    if (role.contains('Ketua')) {
      if (role.contains('Wakil')) {
        roleFg = const Color(0xFF1B3B6F);
        roleBg = const Color(0xFFEFF6FF);
        roleBorder = const Color(0xFFBFDBFE);
      } else {
        roleFg = const Color(0xFF7E22CE);
        roleBg = const Color(0xFFFAF5FF);
        roleBorder = const Color(0xFFD3DCEB);
      }
    } else if (role == 'Sekretaris' || role == 'Bendahara') {
      roleFg = const Color(0xFF1A2B4C);
      roleBg = const Color(0xFFEEF2F8);
      roleBorder = const Color(0xFFD3DCEB);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: const Color(0xFFEFF6FF),
            backgroundImage: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image')) ? NetworkImage(photoUrl) : null,
            child: (photoUrl.isEmpty || photoUrl.startsWith('data:image'))
                ? Text(sName.isNotEmpty ? sName[0].toUpperCase() : 'S', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary))
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$no. $sName', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('NIS: $nis • $cls${joined.isNotEmpty ? ' • $joined' : ''}', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted)),
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: roleBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: roleBorder)),
                  child: Text(role, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: roleFg)),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => _openEditRoleModal(m),
            icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.primary),
            tooltip: 'Ubah Jabatan',
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            onPressed: () => _handleRemoveMember(m),
            icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.danger),
            tooltip: 'Hapus Anggota',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildPendingMemberCard(Map<String, dynamic> m) {
    final sName = (m['student_name'] ?? 'Siswa').toString();
    final nis = (m['nis'] ?? '-').toString();
    final cls = (m['class_name'] ?? 'Kelas ${m['grade'] ?? '-'}').toString();
    final notes = (m['notes'] ?? '').toString().trim();
    final joined = (m['joined_at'] ?? '').toString().split('T').first;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(sName, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFDBEAFE), borderRadius: BorderRadius.circular(6)),
                child: Text(cls, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF1A2B4C))),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text('NIS: $nis • Diajukan: ${joined.isNotEmpty ? joined : 'Baru saja'}', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted)),
          const SizedBox(height: 6),
          Text(
            '"${notes.isNotEmpty ? notes : 'Mengajukan permohonan bergabung ke ekstrakurikuler.'}"',
            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () => _handleApproveReject(m, 'rejected'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Tolak', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: () => _handleApproveReject(m, 'approved'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.check_rounded, size: 15),
                label: const Text('Setujui', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 2: PROGRAM KERJA EKSTRAKURIKULER (PERSIS WEB)
  // ===========================================================================
  Widget _buildProgramsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () => _openProgramModal(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: Text('Tambah Program Kerja', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ),
        const SizedBox(height: 12),

        if (_programs.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Text(
              'Belum ada program kerja yang dirancang. Klik tombol di atas untuk menambah program kerja.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
            ),
          )
        else
          ..._programs.asMap().entries.map((entry) {
            final idx = entry.key;
            final p = entry.value;
            final name = (p['name'] ?? '-').toString();
            final obj = (p['objective'] ?? '').toString().trim();
            final target = (p['target_date'] ?? '').toString().trim();
            final notes = (p['notes'] ?? '').toString().trim();

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: AppColors.border)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${idx + 1}. $name',
                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.primary),
                        onPressed: () => _openProgramModal(editingProgram: p),
                      ),
                      const SizedBox(width: 10),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.danger),
                        onPressed: () => _handleDeleteProgram(p),
                      ),
                    ],
                  ),
                  if (obj.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(obj, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4)),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (target.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(8)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.calendar_today_rounded, size: 11, color: AppColors.textSecondary),
                              const SizedBox(width: 4),
                              Text(target, style: GoogleFonts.jetBrainsMono(fontSize: 10.5, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      if (notes.isNotEmpty)
                        Text('Ket: $notes', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted)),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  // ===========================================================================
  // TAB 3: JURNAL KEGIATAN & PRESENSI PERTEMUAN (PERSIS WEB)
  // ===========================================================================
  Widget _buildActivitiesSection() {
    final list = _filteredActivities;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () => _openActivityModal(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: Text('Catat Pertemuan Baru', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ),
        const SizedBox(height: 10),

        TextField(
          controller: _activitySearchCtrl,
          onChanged: (v) => setState(() => _activitySearch = v),
          style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
          decoration: InputDecoration(
            hintText: 'Cari materi, tanggal, atau lokasi latihan...',
            hintStyle: const TextStyle(fontSize: 11.5),
            prefixIcon: const Icon(Icons.search_rounded, size: 18),
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
          ),
        ),
        const SizedBox(height: 12),

        if (list.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Text(
              'Belum ada jurnal latihan yang tercatat. Klik tombol di atas untuk mencatat sesi latihan baru.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
            ),
          )
        else
          ...list.map(_buildActivityCard),
      ],
    );
  }

  Widget _buildActivityCard(Map<String, dynamic> act) {
    final title = (act['title'] ?? '-').toString();
    final desc = (act['description'] ?? '').toString().trim();
    final eval = (act['evaluation'] ?? '').toString().trim();
    final date = (act['activity_date'] ?? '-').toString();
    final st = (act['start_time'] ?? '').toString().trim();
    final et = (act['end_time'] ?? '').toString().trim();
    final loc = (act['location'] ?? '').toString().trim();
    final photoUrl = (act['photo_url'] ?? act['documentation_url'] ?? '').toString().trim();

    final present = _asInt(act['total_present']);
    final permit = _asInt(act['total_permission']);
    final sick = _asInt(act['total_sick']);
    final absent = _asInt(act['total_absent']);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Tanggal, Jam, Edit & Hapus
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: const Color(0xFFFAF5FF), borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFD3DCEB))),
                child: Text(
                  date,
                  style: GoogleFonts.jetBrainsMono(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF7E22CE)),
                ),
              ),
              if (st.isNotEmpty || et.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text('$st - $et', style: GoogleFonts.jetBrainsMono(fontSize: 10.5, color: AppColors.textMuted)),
              ],
              const Spacer(),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.primary),
                onPressed: () => _openActivityModal(editingActivity: act),
                tooltip: 'Edit Jurnal',
              ),
              const SizedBox(width: 10),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.danger),
                onPressed: () => _handleDeleteActivity(act),
                tooltip: 'Hapus Jurnal',
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Materi + Thumbnail Foto
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary)),
                    if (loc.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(Icons.location_on_rounded, size: 13, color: AppColors.danger),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(loc, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (photoUrl.isNotEmpty) ...[
                const SizedBox(width: 10),
                InkWell(
                  onTap: () => _openActivityPhotoModal(act),
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          ApiEndpoints.resolveMediaUrl(photoUrl),
                          width: 66,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 66,
                            height: 48,
                            color: const Color(0xFFF1F5F9),
                            child: const Icon(Icons.image_outlined, size: 20, color: AppColors.textMuted),
                          ),
                        ),
                      ),
                      const Positioned(
                        top: -5,
                        right: -5,
                        child: CircleAvatar(
                          radius: 8,
                          backgroundColor: AppColors.success,
                          child: Icon(Icons.check, size: 10, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),

          if (desc.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(desc, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4)),
          ],
          if (eval.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text('Evaluasi: $eval', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF92400E))),
            ),
          ],

          const SizedBox(height: 10),
          // Ringkasan Presensi Sesi
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildAttPill('$present Hadir', const Color(0xFF047857), const Color(0xFFECFDF5), const Color(0xFFA7F3D0)),
              if (permit > 0) _buildAttPill('$permit Izin', const Color(0xFF1B3B6F), const Color(0xFFEFF6FF), const Color(0xFFBFDBFE)),
              if (sick > 0) _buildAttPill('$sick Sakit', const Color(0xFFB45309), const Color(0xFFFFFBEB), const Color(0xFFFDE68A)),
              if (absent > 0) _buildAttPill('$absent Alpa', const Color(0xFFBE123C), const Color(0xFFFFF1F2), const Color(0xFFFECDD3)),
            ],
          ),
          const SizedBox(height: 10),

          // Tombol Aksi Sesi: Foto Bukti + Presensi (Persis Web)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openActivityPhotoModal(act),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: Color(0xFFBFDBFE)),
                    backgroundColor: const Color(0xFFEFF6FF),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: Icon(photoUrl.isNotEmpty ? Icons.photo_camera_back_rounded : Icons.camera_alt_rounded, size: 15),
                  label: Text(
                    photoUrl.isNotEmpty ? 'Lihat / Ganti Foto' : 'Upload Foto',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _openAttendanceModal(act),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.how_to_reg_rounded, size: 15),
                  label: const Text('Presensi', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAttPill(String label, Color fg, Color bg, Color border) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6), border: Border.all(color: border)),
      child: Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: fg)),
    );
  }

  // ===========================================================================
  // TAB 4: REKAPITULASI KEHADIRAN ANGGOTA (DATA RIIL /attendance-recap)
  // ===========================================================================
  Widget _buildRecapSection() {
    final list = _filteredRecap;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Rekapitulasi Kehadiran Peserta Didik', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 3),
              Text(
                'Akumulasi kehadiran seluruh anggota aktif dari total $_recapTotalSessions sesi latihan yang telah dilaksanakan.',
                style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _recapSearchCtrl,
                onChanged: (v) => setState(() => _recapSearch = v),
                style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                decoration: InputDecoration(
                  hintText: 'Cari nama atau NIS peserta...',
                  hintStyle: const TextStyle(fontSize: 11.5),
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  filled: true,
                  fillColor: const Color(0xFFF3F5F9),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (list.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Text(
              'Belum ada data rekapitulasi kehadiran anggota.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
            ),
          )
        else
          ...list.asMap().entries.map((entry) {
            final idx = entry.key;
            final rc = entry.value;
            final pct = _asDouble(rc['attendance_percentage']);
            final pctFg = pct >= 80
                ? const Color(0xFF047857)
                : (pct >= 60 ? const Color(0xFFB45309) : AppColors.danger);
            final pctBg = pct >= 80
                ? const Color(0xFFECFDF5)
                : (pct >= 60 ? const Color(0xFFFFFBEB) : const Color(0xFFFFF1F2));
            final pctBorder = pct >= 80
                ? const Color(0xFFA7F3D0)
                : (pct >= 60 ? const Color(0xFFFDE68A) : const Color(0xFFFECDD3));

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.border)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${idx + 1}. ${rc['student_name'] ?? '-'}',
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              'NIS: ${rc['nis'] ?? '-'} • ${rc['class_name'] ?? '-'} • ${rc['role'] ?? rc['member_role'] ?? 'Anggota'}',
                              style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: pctBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: pctBorder)),
                        child: Text(
                          '${pct.toStringAsFixed(pct.truncateToDouble() == pct ? 0 : 1)}%',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w800, color: pctFg),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildAttPill('Hadir: ${_asInt(rc['total_present'])}', const Color(0xFF047857), const Color(0xFFECFDF5), const Color(0xFFA7F3D0)),
                      _buildAttPill('Izin: ${_asInt(rc['total_permission'])}', const Color(0xFF1B3B6F), const Color(0xFFEFF6FF), const Color(0xFFBFDBFE)),
                      _buildAttPill('Sakit: ${_asInt(rc['total_sick'])}', const Color(0xFFB45309), const Color(0xFFFFFBEB), const Color(0xFFFDE68A)),
                      _buildAttPill('Alpa: ${_asInt(rc['total_absent'])}', const Color(0xFFBE123C), const Color(0xFFFFF1F2), const Color(0xFFFECDD3)),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}
