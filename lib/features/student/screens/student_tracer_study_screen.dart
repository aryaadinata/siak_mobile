import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';

class StudentTracerStudyScreen extends StatefulWidget {
  const StudentTracerStudyScreen({super.key});

  @override
  State<StudentTracerStudyScreen> createState() => _StudentTracerStudyScreenState();
}

class _StudentTracerStudyScreenState extends State<StudentTracerStudyScreen> {
  static const List<Map<String, dynamic>> _statusItems = [
    {'id': 'Kuliah', 'label': 'Kuliah', 'desc': 'Perguruan Tinggi', 'icon': Icons.account_balance_rounded},
    {'id': 'Bekerja', 'label': 'Bekerja', 'desc': 'Perusahaan / Instansi', 'icon': Icons.work_rounded},
    {'id': 'Wirausaha', 'label': 'Wirausaha', 'desc': 'Bisnis / Usaha Sendiri', 'icon': Icons.storefront_rounded},
    {'id': 'Mencari Kerja', 'label': 'Mencari Kerja', 'desc': 'Persiapan Karir', 'icon': Icons.manage_search_rounded},
    {'id': 'Lainnya', 'label': 'Lainnya', 'desc': 'Kursus / Lainnya', 'icon': Icons.more_horiz_rounded},
  ];

  static const List<Map<String, String>> _incomeOptions = [
    {'value': '', 'label': '-- Pilih Rentang Penghasilan --'},
    {'value': '< 2 Juta', 'label': '< Rp 2.000.000'},
    {'value': '2 - 5 Juta', 'label': 'Rp 2.000.000 - Rp 5.000.000'},
    {'value': '5 - 10 Juta', 'label': 'Rp 5.000.000 - Rp 10.000.000'},
    {'value': '> 10 Juta', 'label': '> Rp 10.000.000'},
  ];

  UserModel? _user;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isGraduated = false;
  Map<String, dynamic>? _studentData;

  String _status = 'Kuliah';
  String _incomeRange = '';
  final _institutionCtrl = TextEditingController();
  final _majorCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initAndFetch();
  }

  @override
  void dispose() {
    _institutionCtrl.dispose();
    _majorCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  bool _isOfficiallyGraduated(Map<String, dynamic> decoded) {
    if (decoded['success'] != true || decoded['is_graduated'] != true) {
      return false;
    }
    final data = decoded['data'];
    if (data is Map<String, dynamic>) {
      final gradStatus = (data['graduation_status']?.toString() ?? '').trim().toUpperCase();
      if (gradStatus.isNotEmpty) {
        return gradStatus == 'LULUS';
      }
      final studentStatus = (data['student_status']?.toString() ?? '').trim().toLowerCase();
      return studentStatus == 'lulus' || studentStatus == 'alumni';
    }
    return false;
  }

  Future<void> _initAndFetch() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      _user = UserModel.fromJson(userData);
    }
    await _fetchTracer();
  }

  Future<void> _fetchTracer() async {
    if (_user == null || _user!.id.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _isGraduated = false;
          _studentData = null;
          _isLoading = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _isLoading = true);
    try {
      final res = await ApiService.get(ApiEndpoints.studentTracerMe(_user!.id));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && _isOfficiallyGraduated(decoded)) {
          final d = decoded['data'] as Map<String, dynamic>? ?? {};
          final rawStatus = (d['tracer_status']?.toString() ?? '').trim();
          final validStatuses = _statusItems.map((e) => e['id'] as String).toList();
          final rawIncome = (d['income_range']?.toString() ?? '').trim();
          final validIncomes = _incomeOptions.map((e) => e['value']!).toList();
          if (mounted) {
            setState(() {
              _isGraduated = true;
              _studentData = d;
              _status = (rawStatus.isNotEmpty && rawStatus != 'Belum Diisi' && validStatuses.contains(rawStatus))
                  ? rawStatus
                  : 'Kuliah';
              _incomeRange = validIncomes.contains(rawIncome) ? rawIncome : '';
              _institutionCtrl.text = d['institution_name']?.toString() ?? '';
              _majorCtrl.text = d['major_or_position']?.toString() ?? '';
              _phoneCtrl.text = (d['tracer_phone']?.toString().isNotEmpty == true)
                  ? d['tracer_phone'].toString()
                  : (d['student_phone']?.toString() ?? '');
              _emailCtrl.text = (d['tracer_email']?.toString().isNotEmpty == true)
                  ? d['tracer_email'].toString()
                  : (d['student_email']?.toString() ?? '');
              _addressCtrl.text = d['tracer_address']?.toString() ?? '';
              _notesCtrl.text = d['tracer_notes']?.toString() ?? '';
            });
          }
          return;
        }
      }
      if (mounted) {
        setState(() {
          _isGraduated = false;
          _studentData = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isGraduated = false;
          _studentData = null;
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _submitTracer() async {
    if (!_isGraduated || _studentData == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.danger,
          content: Text('Tracer Study hanya dapat diisi oleh siswa yang telah resmi dinyatakan LULUS.'),
        ),
      );
      return;
    }

    final needsDetail = _status == 'Kuliah' || _status == 'Bekerja' || _status == 'Wirausaha';
    if (needsDetail && (_institutionCtrl.text.trim().isEmpty || _majorCtrl.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.warning,
          content: Text('Harap lengkapi detail instansi/perguruan tinggi dan jurusan/jabatan terlebih dahulu.'),
        ),
      );
      return;
    }

    if (_phoneCtrl.text.trim().isEmpty || _emailCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.warning,
          content: Text('Nomor WhatsApp aktif dan alamat Email aktif wajib diisi.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final res = await ApiService.post(ApiEndpoints.studentTracerSubmit, {
        'student_id': _studentData!['student_id'],
        'graduation_year': _studentData!['graduation_year'] ?? DateTime.now().year,
        'status': _status,
        'institution_name': _institutionCtrl.text.trim(),
        'major_or_position': _majorCtrl.text.trim(),
        'income_range': (_status == 'Bekerja' || _status == 'Wirausaha') ? _incomeRange : '',
        'phone': _phoneCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'notes': _notesCtrl.text.trim(),
      });
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: AppColors.success,
              content: Text('Terima kasih! Data Tracer Study alumni berhasil disimpan.'),
            ),
          );
        }
        await _fetchTracer();
      } else {
        final errMsg = (decoded is Map<String, dynamic>)
            ? (decoded['error']?.toString() ?? 'Gagal menyimpan Tracer Study.')
            : 'Gagal menyimpan Tracer Study.';
        throw Exception(errMsg);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _institutionLabel() {
    switch (_status) {
      case 'Kuliah':
        return 'Nama Perguruan Tinggi / Universitas *';
      case 'Bekerja':
        return 'Nama Perusahaan / Instansi Tempat Bekerja *';
      case 'Wirausaha':
        return 'Nama Usaha / Bisnis / Brand *';
      default:
        return 'Lembaga Pelatihan / Keterangan Tambahan';
    }
  }

  String _institutionHint() {
    switch (_status) {
      case 'Kuliah':
        return 'Contoh: Universitas Udayana, ITB, UI, dll.';
      case 'Bekerja':
        return 'Contoh: PT Telkom Indonesia, Bank BCA, dll.';
      case 'Wirausaha':
        return 'Contoh: Kedai Kopi Senja, Adinata Creative, dll.';
      default:
        return 'Contoh: BLK Denpasar, Kursus Mandiri, dll.';
    }
  }

  String _majorLabel() {
    switch (_status) {
      case 'Kuliah':
        return 'Fakultas / Program Studi / Jurusan *';
      case 'Bekerja':
        return 'Posisi / Jabatan Pekerjaan *';
      case 'Wirausaha':
        return 'Bidang Usaha / Sektor *';
      default:
        return 'Fokus Minat / Bidang yang Sedang Ditekuni';
    }
  }

  String _majorHint() {
    switch (_status) {
      case 'Kuliah':
        return 'Contoh: S1 Teknik Informatika, S1 Kedokteran, dll.';
      case 'Bekerja':
        return 'Contoh: Staff IT, Marketing Executive, dll.';
      case 'Wirausaha':
        return 'Contoh: Kuliner / F&B, Fashion, Digital Agency';
      default:
        return 'Contoh: Desain Grafis, Kursus Bahasa Inggris, Bootcamp IT';
    }
  }

  Widget _buildNotGraduatedView() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 16, offset: const Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Icon(Icons.school_rounded, size: 34, color: Color(0xFFD97706)),
              ),
              const SizedBox(height: 16),
              Text(
                'Halaman Khusus Alumni',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary, height: 1.55),
                  children: const [
                    TextSpan(text: 'Menu '),
                    TextSpan(text: 'Tracer Study', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                    TextSpan(text: ' hanya dapat ditampilkan dan diisi oleh siswa yang telah resmi dinyatakan '),
                    TextSpan(text: 'LULUS', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                    TextSpan(text: ' dari sekolah.\nTetap semangat belajar dan selesaikan seluruh rangkaian kegiatan akademik Anda!'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text('Kembali ke Dashboard', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(int number, String title) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            '$number',
            style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.plusJakartaSans(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDec(String label, {String? hint, IconData? prefixIcon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted),
      labelStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600),
      prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 18, color: AppColors.textSecondary) : null,
      filled: true,
      fillColor: const Color(0xFFF3F5F9),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lastUpdated = (_studentData?['tracer_updated_at']?.toString() ?? '').trim();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Tracer Study Alumni',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          IconButton(
            onPressed: _fetchTracer,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
      ),
      body: _isLoading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: AppColors.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Memeriksa status kelulusan & memuat tracer study...',
                    style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                ],
              ),
            )
          : !_isGraduated
              ? _buildNotGraduatedView()
              : RefreshIndicator(
                  onRefresh: _fetchTracer,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Kartu Profil Kelulusan (mirror Web StudentTracerStudyPage)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF1B3B6F), Color(0xFF1A2B4C), Color(0xFF1A2B4C)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(color: const Color(0xFF1B3B6F).withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6)),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981).withValues(alpha: 0.22),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: const Color(0xFF34D399).withValues(alpha: 0.4)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.check_circle_rounded, size: 13, color: Color(0xFF6EE7B7)),
                                      const SizedBox(width: 5),
                                      Text(
                                        'STATUS: ALUMNI RESMI LULUS',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.w800, color: const Color(0xFFA7F3D0)),
                                      ),
                                    ],
                                  ),
                                ),
                                if (lastUpdated.isNotEmpty)
                                  Text(
                                    'Update: $lastUpdated',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 10, color: Colors.white.withValues(alpha: 0.85)),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _studentData?['name']?.toString() ?? '-',
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 17, color: Colors.white),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'NIS: ${_studentData?['nis'] ?? '-'} • NISN: ${_studentData?['nisn'] ?? '-'} • Kelas: ${_studentData?['class_name'] ?? '-'}',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.88)),
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Tahun Lulus', style: GoogleFonts.plusJakartaSans(fontSize: 10, color: const Color(0xFFBFDBFE))),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${_studentData?['graduation_year'] ?? '-'}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('No. Ijazah / SKL', style: GoogleFonts.plusJakartaSans(fontSize: 10, color: const Color(0xFFBFDBFE))),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${_studentData?['certificate_no'] ?? '-'}',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Form Tracer Study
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
                            _buildSectionHeader(1, 'Aktivitas Utama Setelah Lulus *'),
                            const SizedBox(height: 4),
                            Text(
                              'Pilih status yang paling menggambarkan kegiatan Anda saat ini.',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _statusItems.map((item) {
                                final id = item['id'] as String;
                                final active = _status == id;
                                return InkWell(
                                  onTap: () => setState(() => _status = id),
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    width: (MediaQuery.of(context).size.width - 80) / 2,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: active ? AppColors.primary.withValues(alpha: 0.08) : const Color(0xFFF3F5F9),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: active ? AppColors.primary : AppColors.border,
                                        width: active ? 1.6 : 1,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          item['icon'] as IconData,
                                          size: 19,
                                          color: active ? AppColors.primary : AppColors.textSecondary,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item['label'] as String,
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: active ? AppColors.primary : AppColors.textPrimary,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              Text(
                                                item['desc'] as String,
                                                style: GoogleFonts.plusJakartaSans(fontSize: 9.5, color: AppColors.textMuted),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(height: 1, color: AppColors.border),
                            ),

                            _buildSectionHeader(2, 'Detail Kegiatan ($_status)'),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _institutionCtrl,
                              decoration: _inputDec(_institutionLabel(), hint: _institutionHint()),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _majorCtrl,
                              decoration: _inputDec(_majorLabel(), hint: _majorHint()),
                            ),
                            if (_status == 'Bekerja' || _status == 'Wirausaha') ...[
                              const SizedBox(height: 12),
                              DropdownButtonFormField<String>(
                                key: ValueKey('income_$_incomeRange'),
                                initialValue: _incomeRange,
                                decoration: _inputDec(
                                  _status == 'Bekerja'
                                      ? 'Rentang Penghasilan / Gaji per Bulan (Opsional)'
                                      : 'Estimasi Omzet / Penghasilan per Bulan (Opsional)',
                                ),
                                items: _incomeOptions
                                    .map((opt) => DropdownMenuItem(value: opt['value']!, child: Text(opt['label']!, style: GoogleFonts.plusJakartaSans(fontSize: 12.5))))
                                    .toList(),
                                onChanged: (v) => setState(() => _incomeRange = v ?? ''),
                              ),
                            ],

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(height: 1, color: AppColors.border),
                            ),

                            _buildSectionHeader(3, 'Kontak Alumni yang Dapat Dihubungi'),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: _inputDec('Nomor WhatsApp Aktif *', hint: '081234567890', prefixIcon: Icons.phone_rounded),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              decoration: _inputDec('Alamat Email Aktif *', hint: 'alumni@example.com', prefixIcon: Icons.email_outlined),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _addressCtrl,
                              maxLines: 2,
                              decoration: _inputDec('Kota / Alamat Domisili Saat Ini', hint: 'Contoh: Denpasar Barat, Bali', prefixIcon: Icons.location_on_outlined),
                            ),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(height: 1, color: AppColors.border),
                            ),

                            _buildSectionHeader(4, 'Kesan, Pesan & Saran untuk Almamater'),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _notesCtrl,
                              maxLines: 3,
                              decoration: _inputDec(
                                'Pesan / Saran untuk Almamater',
                                hint: 'Berikan saran atau masukan Anda untuk adik-adik kelas selanjutnya...',
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Data Anda bersifat rahasia dan hanya digunakan untuk keperluan akreditasi & pelacakan alumni sekolah.',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              height: 46,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onPressed: _isSaving ? null : _submitTracer,
                                icon: _isSaving
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                    : const Icon(Icons.save_rounded, size: 18),
                                label: Text(
                                  _isSaving ? 'Menyimpan...' : 'Simpan Data Tracer',
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
    );
  }
}
