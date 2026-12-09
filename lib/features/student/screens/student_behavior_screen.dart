import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';

class StudentBehaviorScreen extends StatefulWidget {
  final int initialTab;

  const StudentBehaviorScreen({super.key, this.initialTab = 0});

  @override
  State<StudentBehaviorScreen> createState() => _StudentBehaviorScreenState();
}

class _StudentBehaviorScreenState extends State<StudentBehaviorScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  UserModel? _user;
  int? _activeYearId;

  bool _loadingAch = true;
  List<Map<String, dynamic>> _achievements = [];

  bool _loadingDisc = true;
  List<Map<String, dynamic>> _disciplineNotes = [];
  Map<String, dynamic> _discSummary = {};
  String _violationMode = 'severity';
  String _discSourceFilter = 'all'; // 'all', 'homeroom', 'counselor'

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this, initialIndex: widget.initialTab.clamp(0, 1));
    _initAndFetch();
  }

  @override
  void dispose() {
    _tabController.dispose();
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
    await Future.wait([_fetchAchievements(), _fetchDiscipline()]);
  }

  Future<void> _fetchAchievements() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingAch = false);
      return;
    }
    if (mounted) setState(() => _loadingAch = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentBehaviorNotes(_user!.id, type: 'achievements', academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final notes = (decoded is Map<String, dynamic> && decoded['notes'] is List)
            ? (decoded['notes'] as List).whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        if (mounted) setState(() => _achievements = notes);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingAch = false);
    }
  }

  Future<void> _fetchDiscipline() async {
    if (_user == null) {
      if (mounted) setState(() => _loadingDisc = false);
      return;
    }
    if (mounted) setState(() => _loadingDisc = true);
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentBehaviorNotes(_user!.id, type: 'discipline', academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final notes = (decoded['notes'] is List)
              ? (decoded['notes'] as List).whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          final summary = (decoded['summary'] is Map<String, dynamic>)
              ? decoded['summary'] as Map<String, dynamic>
              : <String, dynamic>{};
          final mode = decoded['violation_mode']?.toString() ?? 'severity';
          if (mounted) {
            setState(() {
              _disciplineNotes = notes;
              _discSummary = summary;
              _violationMode = mode == 'points' ? 'points' : 'severity';
            });
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingDisc = false);
    }
  }

  void _showCertificatePreview(String rawUrl, String title) {
    final resolved = ApiEndpoints.resolveMediaUrl(rawUrl);
    if (resolved.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              color: const Color(0xFFD97706),
              child: Row(
                children: [
                  const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.65),
              child: InteractiveViewer(
                child: Image.network(
                  resolved,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('File sertifikat berupa dokumen/tidak dapat dipratinjau sebagai gambar.'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAchievementsTab() {
    return RefreshIndicator(
      onRefresh: _fetchAchievements,
      child: _loadingAch
          ? const Center(child: CircularProgressIndicator())
          : _achievements.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(26),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: const BoxDecoration(color: Color(0xFFFFFBEB), shape: BoxShape.circle),
                            child: const Icon(Icons.emoji_events_outlined, color: Color(0xFFD97706), size: 34),
                          ),
                          const SizedBox(height: 12),
                          Text('Belum Ada Catatan Prestasi', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
                          const SizedBox(height: 4),
                          Text(
                            'Prestasi dan piagam penghargaan yang didokumentasikan oleh Wali Kelas akan tampil di sini.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _achievements.length,
                  itemBuilder: (ctx, i) {
                    final n = _achievements[i];
                    final cert = n['certificate_file']?.toString() ?? '';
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
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: Text(
                                  n['level']?.toString().isNotEmpty == true ? 'Tingkat ${n['level']}' : 'Prestasi',
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFFB45309)),
                                ),
                              ),
                              Text(
                                n['date']?.toString() ?? '-',
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            n['title']?.toString() ?? '-',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                          ),
                          if ((n['content']?.toString() ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              n['content'].toString(),
                              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            'Dicatat oleh: ${n['teacher_name'] ?? 'Wali Kelas'}',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                          ),
                          if (cert.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () => _showCertificatePreview(cert, n['certificate_name']?.toString() ?? 'Sertifikat Prestasi'),
                              icon: const Icon(Icons.visibility_outlined, size: 16),
                              label: const Text('Lihat Sertifikat / Piagam', style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
    );
  }

  Widget _buildDisciplineTab() {
    final filtered = _disciplineNotes.where((n) {
      final src = n['source']?.toString() ?? 'homeroom';
      if (_discSourceFilter == 'homeroom') return src == 'homeroom';
      if (_discSourceFilter == 'counselor') return src == 'counselor';
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: _fetchDiscipline,
      child: _loadingDisc
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Summary Bar
                Row(
                  children: [
                    if (_violationMode == 'points') ...[
                      Expanded(
                        child: _miniKpi(
                          'Total Poin',
                          '${_discSummary['total_points'] ?? 0}',
                          AppColors.danger,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _miniKpi('Pelanggaran', '${_discSummary['total_violations'] ?? 0}', AppColors.warning),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _miniKpi('Pembinaan', '${_discSummary['total_guidance'] ?? 0}', AppColors.info),
                      ),
                    ] else ...[
                      Expanded(
                        child: _miniKpi('Pelanggaran', '${_discSummary['total_violations'] ?? 0}', AppColors.danger),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _miniKpi('Pembinaan', '${_discSummary['total_guidance'] ?? 0}', AppColors.info),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _miniKpi(
                          'Status',
                          _disciplineNotes.isEmpty ? 'Bersih' : '${_disciplineNotes.length} Data',
                          _disciplineNotes.isEmpty ? AppColors.success : AppColors.warning,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),

                // Source Filter
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _sourceChip('Semua', 'all'),
                      const SizedBox(width: 8),
                      _sourceChip('Wali Kelas', 'homeroom'),
                      const SizedBox(width: 8),
                      _sourceChip('Guru BK', 'counselor'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                if (filtered.isEmpty)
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
                          padding: const EdgeInsets.all(14),
                          decoration: const BoxDecoration(color: Color(0xFFECFDF5), shape: BoxShape.circle),
                          child: const Icon(Icons.verified_user_rounded, color: AppColors.success, size: 34),
                        ),
                        const SizedBox(height: 12),
                        Text('Catatan Kedisiplinan Bersih', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 4),
                        Text(
                          'Tidak ada catatan pelanggaran tata tertib pada periode ini. Pertahankan sikap positif Anda!',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                else
                  ...filtered.map((n) {
                    final sev = (n['severity_level']?.toString() ?? '').toLowerCase();
                    final isCounselor = n['source']?.toString() == 'counselor';
                    final badgeColor = sev == 'berat'
                        ? AppColors.danger
                        : sev == 'sedang'
                            ? AppColors.warning
                            : AppColors.info;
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
                              Wrap(
                                spacing: 6,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (isCounselor ? const Color(0xFF1B3B6F) : AppColors.primary).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      n['source_label']?.toString() ?? (isCounselor ? 'Guru BK' : 'Wali Kelas'),
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: isCounselor ? const Color(0xFF1B3B6F) : AppColors.primary,
                                      ),
                                    ),
                                  ),
                                  if (_violationMode == 'points') ...[
                                    if ((int.tryParse('${n['points'] ?? 0}') ?? 0) > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppColors.danger.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '+${n['points']} POIN',
                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.danger),
                                        ),
                                      ),
                                  ] else if (sev.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: badgeColor.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        sev.toUpperCase(),
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor),
                                      ),
                                    ),
                                ],
                              ),
                              Text(
                                n['date']?.toString() ?? '-',
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(n['title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                          if ((n['content']?.toString() ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(n['content'].toString(), style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary)),
                          ],
                          if ((n['sanction']?.toString() ?? '').isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('Sanksi: ${n['sanction']}', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.danger, fontWeight: FontWeight.w600)),
                          ],
                          if ((n['follow_up']?.toString() ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text('Tindak Lanjut: ${n['follow_up']}', style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textPrimary)),
                          ],
                          const SizedBox(height: 6),
                          Text('Pencatat: ${n['teacher_name'] ?? '-'}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted)),
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }

  Widget _sourceChip(String label, String value) {
    final selected = _discSourceFilter == value;
    return ChoiceChip(
      label: Text(
        label,
        style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: selected ? Colors.white : AppColors.textPrimary),
      ),
      selected: selected,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      onSelected: (_) => setState(() => _discSourceFilter = value),
    );
  }

  Widget _miniKpi(String label, String value, Color color) {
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
          Text(value, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: color)),
          const SizedBox(height: 2),
          Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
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
        title: Text(
          'Catatan Perilaku',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.72),
          labelStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
          tabs: [
            Tab(text: 'Prestasi (${_achievements.length})'),
            Tab(text: 'Disiplin (${_disciplineNotes.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildAchievementsTab(),
          _buildDisciplineTab(),
        ],
      ),
    );
  }
}
