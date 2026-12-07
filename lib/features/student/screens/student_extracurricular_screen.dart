import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';

class StudentExtracurricularScreen extends StatefulWidget {
  final int initialTab;

  const StudentExtracurricularScreen({super.key, this.initialTab = 0});

  @override
  State<StudentExtracurricularScreen> createState() => _StudentExtracurricularScreenState();
}

class _StudentExtracurricularScreenState extends State<StudentExtracurricularScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  UserModel? _user;
  int? _activeYearId;

  // Data Ekskul & Pendaftaran (Tab 0 & 1)
  bool _loadingExtras = true;
  Map<String, dynamic>? _settings;
  Map<String, dynamic>? _studentStats;
  List<Map<String, dynamic>> _extras = [];
  final _searchCtrl = TextEditingController();
  String _selectedCategory = 'Semua Kategori';
  String _enrolledFilter = 'all'; // 'all', 'approved', 'pending'

  // Riwayat Kehadiran (Tab 2)
  bool _loadingAttendance = true;
  Map<String, dynamic>? _attendanceData;
  String _attExtraFilter = 'all';
  String _attStatusFilter = 'all';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this, initialIndex: widget.initialTab.clamp(0, 2));
    _initAndFetch();
  }

  @override
  void dispose() {
    _tabController.dispose();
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
    await Future.wait([_fetchExtras(), _fetchAttendance()]);
  }

  Future<void> _fetchExtras() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingExtras = false);
      return;
    }
    if (mounted) setState(() => _loadingExtras = true);
    try {
      final res = await ApiService.get(ApiEndpoints.studentExtracurriculars(_user!.id));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final list = (decoded['extracurriculars'] is List)
              ? (decoded['extracurriculars'] as List).whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          if (mounted) {
            setState(() {
              _settings = decoded['settings'] as Map<String, dynamic>?;
              _studentStats = decoded['student_stats'] as Map<String, dynamic>?;
              _extras = list;
            });
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingExtras = false);
    }
  }

  Future<void> _fetchAttendance() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingAttendance = false);
      return;
    }
    if (mounted) setState(() => _loadingAttendance = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentExtracurricularAttendance(_user!.id, academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          setState(() => _attendanceData = decoded);
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingAttendance = false);
    }
  }

  Future<void> _showApplyDialog(Map<String, dynamic> extra) async {
    if (_user == null) return;
    final notesCtrl = TextEditingController();
    bool isSubmitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Daftar Ekstrakurikuler',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 4),
                Text(
                  extra['name']?.toString() ?? '-',
                  style: GoogleFonts.plusJakartaSans(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Alasan / Motivasi Bergabung (opsional)',
                    hintText: 'Contoh: Saya ingin mengembangkan minat dan bakat...',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                setModalState(() => isSubmitting = true);
                                try {
                                  final res = await ApiService.post(ApiEndpoints.studentExtracurricularApply, {
                                    'student_id': int.tryParse(_user!.id) ?? _user!.id,
                                    'extracurricular_id': extra['id'],
                                    'notes': notesCtrl.text.trim().isNotEmpty
                                        ? notesCtrl.text.trim()
                                        : 'Pengajuan bergabung dari siswa',
                                  });
                                  final decoded = jsonDecode(res.body);
                                  if (res.statusCode >= 200 && res.statusCode < 300) {
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          backgroundColor: AppColors.success,
                                          content: Text(decoded['message']?.toString() ?? 'Pengajuan bergabung berhasil dikirim!'),
                                        ),
                                      );
                                    }
                                    await _fetchExtras();
                                  } else {
                                    throw Exception(decoded['error'] ?? 'Gagal mendaftar ekstrakurikuler.');
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal: $e')),
                                    );
                                  }
                                } finally {
                                  if (ctx.mounted) setModalState(() => isSubmitting = false);
                                }
                              },
                        child: isSubmitting
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Text('Kirim Pengajuan', style: TextStyle(fontWeight: FontWeight.bold)),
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

  Future<void> _confirmCancel(Map<String, dynamic> extra) async {
    if (_user == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Batalkan Pengajuan?'),
        content: Text('Yakin ingin membatalkan pengajuan bergabung ke "${extra['name']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Kembali')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Batalkan'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    try {
      final res = await ApiService.post(ApiEndpoints.studentExtracurricularCancel, {
        'student_id': int.tryParse(_user!.id) ?? _user!.id,
        'extracurricular_id': extra['id'],
      });
      final decoded = jsonDecode(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: AppColors.success, content: Text('Pengajuan berhasil dibatalkan.')),
          );
        }
        await _fetchExtras();
      } else {
        throw Exception(decoded['error'] ?? 'Gagal membatalkan pengajuan.');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal: $e')),
        );
      }
    }
  }

  Widget _buildAvailableTab() {
    final canRegister = _settings?['can_register'] == true;
    final canApplyMore = _studentStats?['can_apply_more'] != false;
    final maxAllowed = _studentStats?['max_allowed'] ?? _settings?['max_extracurricular_per_student'] ?? 3;
    final totalApplied = _studentStats?['total_applied'] ?? 0;

    final categories = <String>{'Semua Kategori'};
    for (final e in _extras) {
      final c = e['category']?.toString().trim() ?? '';
      if (c.isNotEmpty) categories.add(c);
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _extras.where((e) {
      if (_selectedCategory != 'Semua Kategori' && (e['category']?.toString() ?? '') != _selectedCategory) {
        return false;
      }
      if (q.isNotEmpty) {
        final name = (e['name']?.toString() ?? '').toLowerCase();
        final desc = (e['description']?.toString() ?? '').toLowerCase();
        final adv = (e['advisor_names']?.toString() ?? '').toLowerCase();
        if (!name.contains(q) && !desc.contains(q) && !adv.contains(q)) return false;
      }
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: _fetchExtras,
      child: _loadingExtras
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Banner Status Pendaftaran
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: canRegister ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: canRegister ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            canRegister ? Icons.how_to_reg_rounded : Icons.lock_clock_rounded,
                            size: 18,
                            color: canRegister ? const Color(0xFF047857) : const Color(0xFFB45309),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _settings?['status_label']?.toString() ??
                                  (canRegister ? 'Pendaftaran Ekstrakurikuler Dibuka' : 'Pendaftaran Ditutup'),
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: canRegister ? const Color(0xFF047857) : const Color(0xFF92400E),
                              ),
                            ),
                          ),
                          Text(
                            'Kuota: $totalApplied/$maxAllowed',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      if ((_settings?['announcement']?.toString() ?? '').isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          _settings!['announcement'].toString(),
                          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Search & Kategori
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Cari ekstrakurikuler atau pembina...',
                    hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: AppColors.primary),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: categories.map((c) {
                      final sel = _selectedCategory == c;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            c,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: sel ? Colors.white : AppColors.textPrimary,
                            ),
                          ),
                          selected: sel,
                          selectedColor: AppColors.primary,
                          backgroundColor: Colors.white,
                          side: BorderSide(color: sel ? AppColors.primary : AppColors.border),
                          onSelected: (_) => setState(() => _selectedCategory = c),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),

                if (filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: Text('Tidak ada ekstrakurikuler ditemukan.')),
                  )
                else
                  ...filtered.map((e) => _buildExtraCard(e, canRegister: canRegister, canApplyMore: canApplyMore)),
              ],
            ),
    );
  }

  Widget _buildEnrolledTab() {
    final mine = _extras.where((e) {
      final st = e['my_application_status']?.toString();
      if (st != 'approved' && st != 'pending') return false;
      if (_enrolledFilter == 'approved') return st == 'approved';
      if (_enrolledFilter == 'pending') return st == 'pending';
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: _fetchExtras,
      child: _loadingExtras
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    _enrolledChip('Semua', 'all'),
                    const SizedBox(width: 8),
                    _enrolledChip('Aktif', 'approved'),
                    const SizedBox(width: 8),
                    _enrolledChip('Menunggu', 'pending'),
                  ],
                ),
                const SizedBox(height: 12),
                if (mine.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.military_tech_outlined, size: 40, color: AppColors.textMuted),
                        const SizedBox(height: 10),
                        Text('Belum Mengikuti Ekstrakurikuler', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5)),
                        const SizedBox(height: 4),
                        Text(
                          'Buka tab Data Ekskul untuk melihat daftar ekstrakurikuler yang tersedia.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                else
                  ...mine.map((e) => _buildExtraCard(e, canRegister: false, canApplyMore: false)),
              ],
            ),
    );
  }

  Widget _enrolledChip(String label, String val) {
    final sel = _enrolledFilter == val;
    return ChoiceChip(
      label: Text(
        label,
        style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: sel ? Colors.white : AppColors.textPrimary),
      ),
      selected: sel,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      side: BorderSide(color: sel ? AppColors.primary : AppColors.border),
      onSelected: (_) => setState(() => _enrolledFilter = val),
    );
  }

  Widget _buildExtraCard(Map<String, dynamic> e, {required bool canRegister, required bool canApplyMore}) {
    final myStatus = e['my_application_status']?.toString();
    final isApproved = myStatus == 'approved';
    final isPending = myStatus == 'pending';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  e['category']?.toString() ?? 'Umum',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF1B3B6F)),
                ),
              ),
              if (isApproved)
                _statusPill(e['my_role']?.toString() ?? 'Anggota Aktif', const Color(0xFF047857), const Color(0xFFECFDF5))
              else if (isPending)
                _statusPill('Menunggu Persetujuan', const Color(0xFFB45309), const Color(0xFFFFFBEB)),
            ],
          ),
          const SizedBox(height: 8),
          Text(e['name']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
          if ((e['description']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              e['description'].toString(),
              style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 8),
          if ((e['advisor_names']?.toString() ?? '').isNotEmpty)
            Text('Pembina: ${e['advisor_names']}', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textPrimary)),
          if ((e['schedule_day']?.toString() ?? '').isNotEmpty)
            Text(
              'Jadwal: ${e['schedule_day']} ${e['schedule_time'] ?? ''}',
              style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          if ((e['location']?.toString() ?? '').isNotEmpty)
            Text('Lokasi: ${e['location']}', style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary)),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${e['total_approved_members'] ?? 0} anggota aktif',
                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
              ),
              if (isPending)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(color: AppColors.danger),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  ),
                  onPressed: () => _confirmCancel(e),
                  child: const Text('Batalkan Ajuan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                )
              else if (!isApproved && canRegister && canApplyMore)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                  onPressed: () => _showApplyDialog(e),
                  child: const Text('Daftar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceTab() {
    final summary = _attendanceData?['summary'] as Map<String, dynamic>?;
    final myExtras = (_attendanceData?['my_extracurriculars'] is List)
        ? (_attendanceData!['my_extracurriculars'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    final records = (_attendanceData?['attendance_history'] is List)
        ? (_attendanceData!['attendance_history'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];

    final filtered = records.where((r) {
      if (_attExtraFilter != 'all' && '${r['extracurricular_id']}' != _attExtraFilter) return false;
      if (_attStatusFilter != 'all' && (r['status']?.toString() ?? '') != _attStatusFilter) return false;
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: _fetchAttendance,
      child: _loadingAttendance
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // 4 Ringkasan Presensi Ekskul
                Row(
                  children: [
                    _attKpi('Kehadiran', '${summary?['attendance_rate'] ?? 100}%', AppColors.success),
                    const SizedBox(width: 8),
                    _attKpi('Hadir', '${summary?['present'] ?? 0}', const Color(0xFF047857)),
                    const SizedBox(width: 8),
                    _attKpi('Izin/Sakit', '${(summary?['permission'] ?? 0) + (summary?['sick'] ?? 0)}', AppColors.warning),
                    const SizedBox(width: 8),
                    _attKpi('Alpa', '${summary?['absent'] ?? 0}', AppColors.danger),
                  ],
                ),
                const SizedBox(height: 12),

                if (myExtras.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey('att_extra_$_attExtraFilter'),
                    initialValue: _attExtraFilter,
                    decoration: InputDecoration(
                      labelText: 'Filter Ekstrakurikuler',
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      const DropdownMenuItem(value: 'all', child: Text('Semua Ekstrakurikuler', style: TextStyle(fontSize: 13))),
                      ...myExtras.map((m) => DropdownMenuItem(
                            value: '${m['id']}',
                            child: Text(m['name']?.toString() ?? '-', style: const TextStyle(fontSize: 13)),
                          )),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _attExtraFilter = v);
                    },
                  ),
                  const SizedBox(height: 10),
                ],

                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['all', 'Hadir', 'Izin', 'Sakit', 'Alpa'].map((s) {
                      final sel = _attStatusFilter == s;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            s == 'all' ? 'Semua' : s,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: sel ? Colors.white : AppColors.textPrimary,
                            ),
                          ),
                          selected: sel,
                          selectedColor: AppColors.primary,
                          backgroundColor: Colors.white,
                          side: BorderSide(color: sel ? AppColors.primary : AppColors.border),
                          onSelected: (_) => setState(() => _attStatusFilter = s),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),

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
                        const Icon(Icons.fact_check_outlined, size: 38, color: AppColors.textMuted),
                        const SizedBox(height: 10),
                        Text('Belum Ada Riwayat Pertemuan', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 4),
                        Text(
                          'Riwayat kehadiran kegiatan ekstrakurikuler dari pembina akan muncul di sini.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                else
                  ...filtered.map((rec) {
                    final st = rec['status']?.toString() ?? 'Belum Presensi';
                    final fg = st == 'Hadir'
                        ? const Color(0xFF047857)
                        : st == 'Izin'
                            ? const Color(0xFF1B3B6F)
                            : st == 'Sakit'
                                ? const Color(0xFFB45309)
                                : st == 'Alpa'
                                    ? AppColors.danger
                                    : AppColors.textSecondary;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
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
                                  rec['extracurricular_name']?.toString() ?? '-',
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primary),
                                ),
                              ),
                              _statusPill(st, fg, fg.withValues(alpha: 0.12)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            rec['activity_title']?.toString() ?? 'Pertemuan Ekstrakurikuler',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${rec['activity_date'] ?? '-'} • ${rec['location'] ?? '-'}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }

  Widget _attKpi(String label, String val, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Text(val, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: color)),
            const SizedBox(height: 2),
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10, color: AppColors.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _statusPill(String text, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 10.5, fontWeight: FontWeight.bold)),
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
        title: Text(
          'Ekstrakurikuler Siswa',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.72),
          labelStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
          tabs: const [
            Tab(text: 'Ekskul Diikuti'),
            Tab(text: 'Kehadiran'),
            Tab(text: 'Data Ekskul'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildEnrolledTab(),
          _buildAttendanceTab(),
          _buildAvailableTab(),
        ],
      ),
    );
  }
}
