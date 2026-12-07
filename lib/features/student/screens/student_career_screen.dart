import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';

class StudentCareerScreen extends StatefulWidget {
  const StudentCareerScreen({super.key});

  @override
  State<StudentCareerScreen> createState() => _StudentCareerScreenState();
}

class _StudentCareerScreenState extends State<StudentCareerScreen> {
  static const Color _accent = Color(0xFF1B3B6F);

  static const List<String> _pathways = [
    'Kuliah (PTN/PTS)',
    'Bekerja / Industri',
    'Wirausaha / Bisnis',
    'Sekolah Kedinasan / TNI-Polri',
    'Kursus / Pelatihan Vokasi',
    'Belum Menentukan',
  ];

  static const List<String> _quickInterests = [
    'Teknologi & Coding',
    'Desain & Multimedia',
    'Bisnis & Pemasaran',
    'Kesehatan',
    'Teknik & Otomotif',
    'Bahasa & Komunikasi',
    'Olahraga',
    'Seni & Musik',
    'Organisasi',
    'Kuliner & Perhotelan',
  ];

  static const List<String> _parentSupports = [
    'Sangat Mendukung',
    'Mendukung',
    'Perlu Diskusi',
    'Belum Dibahas',
  ];

  final _institutionCtrl = TextEditingController();
  final _majorJobCtrl = TextEditingController();
  final _interestsCtrl = TextEditingController();
  final _strengthsCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  UserModel? _user;
  bool _loading = true;
  bool _saving = false;
  Map<String, dynamic>? _latest;
  Map<String, dynamic>? _counselor;

  String _selectedPathway = 'Kuliah (PTN/PTS)';
  String _selectedParentSupport = 'Mendukung';

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _institutionCtrl.dispose();
    _majorJobCtrl.dispose();
    _interestsCtrl.dispose();
    _strengthsCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      _user = UserModel.fromJson(userData);
    }
    await _fetchCareer();
  }

  Future<void> _fetchCareer() async {
    if (_user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (mounted) setState(() => _loading = true);
    try {
      final sid = int.tryParse(_user!.id);
      final res = await ApiService.get(ApiEndpoints.studentCareer(studentId: sid));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final latest = decoded['latest'] is Map<String, dynamic>
              ? decoded['latest'] as Map<String, dynamic>
              : null;
          final counselor = decoded['counselor'] is Map<String, dynamic>
              ? decoded['counselor'] as Map<String, dynamic>
              : null;
          if (mounted) {
            setState(() {
              _latest = latest;
              _counselor = counselor;
              if (latest != null) {
                final pw = latest['career_pathway']?.toString() ?? '';
                if (_pathways.contains(pw)) _selectedPathway = pw;
                final ps = latest['parent_support']?.toString() ?? '';
                if (_parentSupports.contains(ps)) _selectedParentSupport = ps;
                _institutionCtrl.text = latest['target_institution']?.toString() ?? '';
                _majorJobCtrl.text = latest['target_major_or_job']?.toString() ?? '';
                _interestsCtrl.text = latest['interests_talents']?.toString() ?? '';
                _strengthsCtrl.text = latest['academic_strengths']?.toString() ?? '';
                _notesCtrl.text = latest['student_notes']?.toString() ?? '';
              }
            });
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _appendInterest(String chip) {
    final cur = _interestsCtrl.text.trim();
    if (cur.toLowerCase().contains(chip.toLowerCase())) return;
    setState(() {
      _interestsCtrl.text = cur.isEmpty ? chip : '$cur, $chip';
    });
  }

  Future<void> _submit() async {
    if (_user == null) return;
    if (_interestsCtrl.text.trim().isEmpty && _majorJobCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.warning,
          content: Text('Mohon isi minimal Minat & Bakat atau Jurusan/Profesi impian Anda.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final res = await ApiService.post(ApiEndpoints.studentCareer(), {
        'student_id': int.tryParse(_user!.id) ?? _user!.id,
        'career_pathway': _selectedPathway,
        'target_institution': _institutionCtrl.text.trim(),
        'target_major_or_job': _majorJobCtrl.text.trim(),
        'interests_talents': _interestsCtrl.text.trim(),
        'academic_strengths': _strengthsCtrl.text.trim(),
        'parent_support': _selectedParentSupport,
        'student_notes': _notesCtrl.text.trim(),
      });
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 || res.statusCode == 201) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.success,
              content: Text(decoded['message']?.toString() ?? 'Rencana karir berhasil dikirim ke Guru BK!'),
            ),
          );
        }
        await _fetchCareer();
      } else {
        throw Exception(decoded['error'] ?? 'Gagal menyimpan data karir.');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text(e.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusText = _latest?['status']?.toString().trim().isNotEmpty == true
        ? _latest!['status'].toString()
        : 'Belum Mengisi';
    final rawBkName = _latest?['counselor_name']?.toString().trim() ?? '';
    final counselorName = _counselor?['name']?.toString() ??
        (rawBkName.isNotEmpty && rawBkName != '-' ? rawBkName : null);
    final bkNotes = _latest?['counseling_notes']?.toString().trim() ?? '';
    final bkAction = _latest?['action_plan']?.toString().trim() ?? '';
    final bkRiasec = _latest?['riasec_or_psychotest']?.toString().trim() ?? '';
    final hasBkFeedback = bkNotes.isNotEmpty || bkAction.isNotEmpty || bkRiasec.isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Minat Bakat & Rencana Karir',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 16.5,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _accent))
          : RefreshIndicator(
              onRefresh: _fetchCareer,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  // Header Status Card
                  Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1A2B4C), Color(0xFF1B3B6F), Color(0xFF1B3B6F)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.explore_rounded, color: Colors.white, size: 22),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Pemetaan Karir Mandiri',
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    counselorName != null
                                        ? 'Guru BK Pendamping: $counselorName'
                                        : 'Terhubung langsung ke Guru BK sekolah',
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white.withValues(alpha: 0.88),
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                'Status: $statusText',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (_latest?['career_code'] != null)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  'Kode: ${_latest!['career_code']}',
                                  style: GoogleFonts.jetBrainsMono(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Arahan & Hasil Asesmen Guru BK (Read-Only)
                  Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: hasBkFeedback ? const Color(0xFFECFDF5) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: hasBkFeedback ? const Color(0xFFA7F3D0) : AppColors.border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              hasBkFeedback ? Icons.verified_rounded : Icons.psychology_outlined,
                              size: 19,
                              color: hasBkFeedback ? const Color(0xFF059669) : _accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Arahan & Hasil Asesmen Guru BK',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: hasBkFeedback ? const Color(0xFF065F46) : AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (!hasBkFeedback)
                          Text(
                            'Belum ada catatan/hasil asesmen dari Guru BK. Lengkapi formulir rencana karir di bawah agar Guru BK dapat memberikan rekomendasi terbaik untuk Anda.',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.8,
                              color: AppColors.textSecondary,
                              height: 1.4,
                            ),
                          )
                        else ...[
                          if (bkRiasec.isNotEmpty) ...[
                            Text(
                              'Hasil Tes Minat / RIASEC:',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF047857),
                              ),
                            ),
                            Text(
                              bkRiasec,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.2,
                                color: const Color(0xFF064E3B),
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (bkNotes.isNotEmpty) ...[
                            Text(
                              'Catatan & Rekomendasi Guru BK:',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF047857),
                              ),
                            ),
                            Text(
                              bkNotes,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.2,
                                color: const Color(0xFF064E3B),
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (bkAction.isNotEmpty) ...[
                            Text(
                              'Rencana Tindak Lanjut:',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF047857),
                              ),
                            ),
                            Text(
                              bkAction,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.2,
                                color: const Color(0xFF064E3B),
                                height: 1.35,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Form Isian Mandiri Siswa
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Formulir Rencana Pasca Lulus',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Pilih jalur rencana utama dan ceritakan minat bakat Anda.',
                          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 14),

                        Text(
                          'Jalur Utama Setelah Lulus *',
                          style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _pathways.map((pw) {
                            final selected = _selectedPathway == pw;
                            return ChoiceChip(
                              label: Text(
                                pw,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: selected ? Colors.white : AppColors.textPrimary,
                                ),
                              ),
                              selected: selected,
                              selectedColor: _accent,
                              backgroundColor: const Color(0xFFF3F5F9),
                              side: BorderSide(color: selected ? _accent : AppColors.border),
                              onSelected: (_) => setState(() => _selectedPathway = pw),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),

                        TextField(
                          controller: _institutionCtrl,
                          decoration: InputDecoration(
                            labelText: 'Kampus / Instansi / Perusahaan Impian',
                            hintText: 'Contoh: Universitas Udayana / PT Telkom / STAN',
                            prefixIcon: const Icon(Icons.account_balance_outlined, size: 19),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: _majorJobCtrl,
                          decoration: InputDecoration(
                            labelText: 'Jurusan / Profesi / Bidang Usaha Impian *',
                            hintText: 'Contoh: Teknik Informatika / Desain Grafis',
                            prefixIcon: const Icon(Icons.work_outline_rounded, size: 19),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: _interestsCtrl,
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: 'Minat, Hobi & Bakat Utama *',
                            hintText: 'Ceritakan hobi, bakat, atau bidang yang Anda sukai...',
                            alignLabelWithHint: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _quickInterests.map((chip) {
                            final active = _interestsCtrl.text.toLowerCase().contains(chip.toLowerCase());
                            return ActionChip(
                              label: Text(
                                '+ $chip',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: active ? Colors.white : _accent,
                                ),
                              ),
                              backgroundColor: active ? _accent : const Color(0xFFEEF2F8),
                              side: BorderSide(color: active ? _accent : const Color(0xFFD3DCEB)),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _appendInterest(chip),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),

                        TextField(
                          controller: _strengthsCtrl,
                          decoration: InputDecoration(
                            labelText: 'Mata Pelajaran Favorit / Unggulan',
                            hintText: 'Contoh: Matematika, Informatika, Bahasa Inggris',
                            prefixIcon: const Icon(Icons.auto_stories_outlined, size: 19),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 12),

                        DropdownButtonFormField<String>(
                          initialValue: _selectedParentSupport,
                          decoration: InputDecoration(
                            labelText: 'Dukungan Orang Tua / Keluarga',
                            prefixIcon: const Icon(Icons.family_restroom_rounded, size: 19),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: _parentSupports
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedParentSupport = v);
                          },
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: _notesCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: 'Pertanyaan / Catatan untuk Guru BK (Opsional)',
                            hintText: 'Tuliskan hal yang ingin Anda konsultasikan...',
                            alignLabelWithHint: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 18),

                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton.icon(
                            onPressed: _saving ? null : _submit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : const Icon(Icons.send_rounded, size: 18),
                            label: Text(
                              _saving
                                  ? 'Menyimpan...'
                                  : (_latest != null ? 'Perbarui & Kirim ke Guru BK' : 'Simpan & Kirim ke Guru BK'),
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 13.5),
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
  }
}
