import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/utils/pdf_download_helper.dart';
import '../../auth/models/user_model.dart';
import 'student_finance_screen.dart';
import 'student_library_screen.dart';

class StudentSklScreen extends StatefulWidget {
  const StudentSklScreen({super.key});

  @override
  State<StudentSklScreen> createState() => _StudentSklScreenState();
}

class _StudentSklScreenState extends State<StudentSklScreen> {
  UserModel? _user;
  bool _isLoading = true;
  String? _infoMessage;
  Map<String, dynamic>? _data;
  Timer? _countdownTimer;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _initAndFetch();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  Future<void> _initAndFetch() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      _user = UserModel.fromJson(userData);
    }
    await _fetchSkl();
  }

  bool _hasOfficialGraduationDecision(Map<String, dynamic> decoded) {
    if (decoded['success'] != true) return false;
    if (decoded['has_graduation_decision'] == true) return true;
    final data = decoded['data'];
    final gradStatus = (decoded['graduation_status']?.toString() ??
            (data is Map<String, dynamic> ? data['graduation_status']?.toString() : null) ??
            '')
        .trim()
        .toUpperCase();
    if (gradStatus == 'LULUS' || gradStatus == 'TIDAK LULUS' || gradStatus == 'DITUNDA') {
      return true;
    }
    if (decoded['is_graduated'] == true && data is Map<String, dynamic>) {
      final studentStatus = (data['student_status']?.toString() ?? '').trim().toLowerCase();
      return studentStatus == 'lulus' || studentStatus == 'alumni';
    }
    return false;
  }

  Future<void> _fetchSkl() async {
    if (_user == null || _user!.id.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _data = null;
          _infoMessage = 'Data sesi siswa tidak ditemukan. Silakan login kembali.';
          _isLoading = false;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _isLoading = true;
        _infoMessage = null;
      });
    }
    try {
      // Pastikan siswa sudah memiliki keputusan kelulusan resmi (LULUS / TIDAK LULUS / DITUNDA)
      final tracerRes = await ApiService.get(ApiEndpoints.studentTracerMe(_user!.id));
      bool hasDecision = false;
      if (tracerRes.statusCode == 200) {
        final tracerJson = jsonDecode(tracerRes.body);
        if (tracerJson is Map<String, dynamic>) {
          hasDecision = _hasOfficialGraduationDecision(tracerJson);
        }
      }
      if (!hasDecision) {
        if (mounted) {
          setState(() {
            _data = null;
            _infoMessage =
                'Pengumuman kelulusan dan layanan SKL hanya tersedia bagi siswa yang telah ditetapkan status kelulusannya oleh sekolah.';
            _isLoading = false;
          });
        }
        return;
      }

      final res = await ApiService.get(ApiEndpoints.studentSklView(_user!.id));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic>) {
        final grad = decoded['graduation'] as Map<String, dynamic>?;
        final gradStatus = (grad?['status']?.toString() ?? '').trim().toUpperCase();
        if (gradStatus != 'LULUS' && gradStatus != 'TIDAK LULUS' && gradStatus != 'DITUNDA') {
          if (mounted) {
            setState(() {
              _data = null;
              _infoMessage = 'Proses penetapan kelulusan belum dilakukan oleh pihak sekolah untuk data Anda.';
            });
          }
          return;
        }
        if (mounted) {
          setState(() => _data = decoded);
          _setupCountdown(decoded);
        }
      } else {
        final msg = (decoded is Map<String, dynamic>)
            ? (decoded['error']?.toString() ?? decoded['detail']?.toString())
            : null;
        if (mounted) {
          setState(() {
            _data = null;
            _infoMessage = msg ?? 'Data kelulusan Anda belum tersedia.';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _data = null;
          _infoMessage = 'Gagal memuat data kelulusan dari server ($e).';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _setupCountdown(Map<String, dynamic> data) {
    _countdownTimer?.cancel();
    if (data['is_open'] == true) {
      setState(() => _remaining = Duration.zero);
      return;
    }
    final dtStr = data['announcement_datetime']?.toString() ?? '';
    final target = DateTime.tryParse(dtStr);
    if (target == null) {
      setState(() => _remaining = Duration.zero);
      return;
    }

    // Sinkronkan dengan waktu server agar perubahan jam lokal perangkat tidak bisa melewati countdown
    final serverDt = DateTime.tryParse(data['server_time']?.toString() ?? '');
    final Duration clockOffset = serverDt != null ? serverDt.difference(DateTime.now()) : Duration.zero;

    void tick() {
      final serverNow = DateTime.now().add(clockOffset);
      final diff = target.difference(serverNow);
      if (!mounted) return;
      if (diff.isNegative || diff == Duration.zero) {
        _countdownTimer?.cancel();
        setState(() => _remaining = Duration.zero);
        // Muat ulang dari server saat waktu pengumuman tiba agar tervalidasi resmi
        _fetchSkl();
      } else {
        setState(() => _remaining = diff);
      }
    }

    tick();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  String _formatRp(dynamic val) {
    final n = double.tryParse('${val ?? 0}')?.round() ?? 0;
    final str = n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return 'Rp $str';
  }

  String _formatDateIndo(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw.trim() == '-') return '-';
    final parts = raw.trim().split('T').first.split('-');
    if (parts.length != 3) return raw;
    const months = [
      '',
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    final m = int.tryParse(parts[1]) ?? 0;
    final day = int.tryParse(parts[2])?.toString() ?? parts[2];
    final monthName = (m >= 1 && m <= 12) ? months[m] : parts[1];
    return '$day $monthName ${parts[0]}';
  }

  String _formatDateTimeIndo(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Akan segera diumumkan oleh pihak sekolah';
    final dt = DateTime.tryParse(raw);
    if (dt == null) return raw;
    final local = dt.toLocal();
    final datePart = _formatDateIndo(
      '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}',
    );
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$datePart, pukul $hh:$mm';
  }

  void _showSklSheetPreviewDialog() {
    if (_data == null) return;
    final grad = _data!['graduation'] as Map<String, dynamic>?;
    final status = (grad?['status']?.toString() ?? '').trim().toUpperCase();
    if (status != 'LULUS') return;
    showDialog(
      context: context,
      builder: (ctx) => _SklPreviewDialog(
        data: _data!,
        formatDateIndo: _formatDateIndo,
        onDownloadSuccess: _fetchSkl,
      ),
    );
  }

  Widget _buildCountdownUnit(int val, String label, Color valColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val.toString().padLeft(2, '0'),
                maxLines: 1,
                style: GoogleFonts.jetBrainsMono(color: valColor, fontSize: 22, fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label.toUpperCase(),
              style: GoogleFonts.plusJakartaSans(color: const Color(0xFFCBD5E1), fontSize: 9.5, fontWeight: FontWeight.w600, letterSpacing: 0.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIdentityField(String label, String value, {bool mono = false, Color? valueColor, bool bold = true}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textMuted)),
        const SizedBox(height: 2),
        Text(
          value.isNotEmpty ? value : '-',
          style: mono
              ? GoogleFonts.jetBrainsMono(
                  fontSize: 12,
                  fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                  color: valueColor ?? AppColors.textPrimary,
                )
              : GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                  color: valueColor ?? AppColors.textPrimary,
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isActuallyOpen = _data != null && _data!['is_open'] == true;
    final student = _data?['student'] as Map<String, dynamic>?;
    final graduation = _data?['graduation'] as Map<String, dynamic>?;
    final settings = _data?['settings'] as Map<String, dynamic>?;
    final arrears = _data?['arrears_detail'] as Map<String, dynamic>?;
    final libArrears = _data?['library_arrears_detail'] as Map<String, dynamic>?;

    final officialStatus = (graduation?['status']?.toString() ?? '').trim().toUpperCase();
    final isPassed = officialStatus == 'LULUS';
    final isFailed = officialStatus == 'TIDAK LULUS';
    final isDeferred = officialStatus == 'DITUNDA';
    final schoolNotes = (graduation?['notes']?.toString() ?? '').trim();

    final isBlockedFinance = isPassed && _data?['is_blocked_by_finance'] == true;
    final isBlockedLibrary = isPassed && _data?['is_blocked_by_library'] == true;
    final isBlocked = isBlockedFinance || isBlockedLibrary;

    final avgScore = double.tryParse('${graduation?['average_score'] ?? 0}') ?? 0;
    final schoolName = settings?['school_name']?.toString() ?? 'SMA Negeri 4 Singaraja';
    final academicYear = settings?['academic_year']?.toString() ?? '2026/2027';

    final bannerGradientColors = isFailed
        ? const [Color(0xFFBE123C), Color(0xFF991B1B), Color(0xFF881337)]
        : isDeferred
            ? const [Color(0xFFD97706), Color(0xFFEA580C), Color(0xFF92400E)]
            : isBlocked
                ? const [Color(0xFFB45309), Color(0xFF9F1239), Color(0xFF991B1B)]
                : const [Color(0xFF059669), Color(0xFF0D9488), Color(0xFF047857)];
    final bannerShadowColor = isFailed
        ? const Color(0xFF991B1B)
        : isDeferred
            ? const Color(0xFFD97706)
            : isBlocked
                ? const Color(0xFF9F1239)
                : const Color(0xFF059669);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'SKL Online',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          IconButton(onPressed: _fetchSkl, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchSkl,
        child: _isLoading
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(
                      'Memeriksa Status Kelulusan & SKL Anda...',
                      style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              )
            : (_infoMessage != null || _data == null)
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(26),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: const BoxDecoration(color: Color(0xFFFFFBEB), shape: BoxShape.circle),
                              child: const Icon(Icons.info_outline_rounded, color: Color(0xFFD97706), size: 34),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Informasi Kelulusan',
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16.5, color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _infoMessage ??
                                  'Layanan Surat Keterangan Lulus (SKL) hanya tersedia bagi siswa yang telah resmi dinyatakan LULUS.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary, height: 1.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // =========================================================
                      // KONDISI 1: PENGUMUMAN BELUM DIBUKA (COUNTDOWN TIMER)
                      // =========================================================
                      if (!isActuallyOpen) ...[
                        Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF172554), Color(0xFF0F172A), Color(0xFF1E1B4B)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(color: const Color(0xFF0F172A).withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 8)),
                            ],
                          ),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF3B82F6).withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: const Color(0xFF60A5FA).withValues(alpha: 0.35)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.schedule_rounded, size: 13, color: Color(0xFF93C5FD)),
                                    const SizedBox(width: 6),
                                    Text(
                                      'MENGHITUNG MUNDUR',
                                      style: GoogleFonts.plusJakartaSans(
                                        color: const Color(0xFF93C5FD),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Pengumuman Kelulusan Kelas XII',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$schoolName - Tahun Pelajaran $academicYear',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(color: const Color(0xFFCBD5E1), fontSize: 12),
                              ),
                              const SizedBox(height: 20),
                              Row(
                                children: [
                                  _buildCountdownUnit(_remaining.inDays, 'Hari', const Color(0xFF34D399)),
                                  const SizedBox(width: 8),
                                  _buildCountdownUnit(_remaining.inHours % 24, 'Jam', Colors.white),
                                  const SizedBox(width: 8),
                                  _buildCountdownUnit(_remaining.inMinutes % 60, 'Menit', Colors.white),
                                  const SizedBox(width: 8),
                                  _buildCountdownUnit(_remaining.inSeconds % 60, 'Detik', const Color(0xFFFBBF24)),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      'Jadwal Resmi Pembukaan:',
                                      style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      _formatDateTimeIndo(_data?['announcement_datetime']?.toString()),
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.plusJakartaSans(color: const Color(0xFFCBD5E1), fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        // =========================================================
                        // KONDISI 2: PENGUMUMAN TELAH DIBUKA (PERSIS WEB)
                        // =========================================================
                        // 1. BANNER STATUS KELULUSAN (LULUS / TIDAK LULUS / DITUNDA)
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: bannerGradientColors,
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(
                                color: bannerShadowColor.withValues(alpha: 0.25),
                                blurRadius: 16,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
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
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.verified_user_rounded, size: 13, color: Colors.white),
                                        const SizedBox(width: 5),
                                        Text(
                                          'Hasil Resmi Kelulusan',
                                          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isFailed)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.25),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.cancel_outlined, size: 12, color: Colors.white),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Tidak Lulus',
                                            style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (isDeferred)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.hourglass_top_rounded, size: 12, color: Colors.white),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Penetapan Ditunda',
                                            style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (isBlocked)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF43F5E).withValues(alpha: 0.8),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.lock_rounded, size: 12, color: Colors.white),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Dokumen SKL Terkunci',
                                            style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              RichText(
                                text: TextSpan(
                                  text: isPassed
                                      ? 'SELAMAT! ANDA DINYATAKAN '
                                      : isFailed
                                          ? 'PENGUMUMAN: ANDA DINYATAKAN '
                                          : 'STATUS KELULUSAN ANDA ',
                                  style: GoogleFonts.plusJakartaSans(
                                    color: Colors.white,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.4,
                                    height: 1.25,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: officialStatus,
                                      style: const TextStyle(
                                        decoration: TextDecoration.underline,
                                        decorationThickness: 2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                isPassed
                                    ? 'Dari Satuan Pendidikan $schoolName Tahun Pelajaran $academicYear. '
                                        '${isBlocked ? 'Namun akses pratinjau dan cetak dokumen Surat Keterangan Lulus (SKL) resmi belum dapat dibuka karena masih terdapat kewajiban administrasi yang belum diselesaikan.' : 'Dokumen Surat Keterangan Lulus (SKL) resmi terverifikasi telah siap dilihat dan diunduh.'}'
                                    : isFailed
                                        ? 'Berdasarkan hasil rapat pleno dewan guru $schoolName Tahun Pelajaran $academicYear, Anda dinyatakan TIDAK LULUS. Tetap semangat — silakan segera menghubungi Wali Kelas atau Wakil Kepala Sekolah Bidang Kurikulum untuk informasi tindak lanjut dan pendampingan akademik.'
                                        : 'Keputusan kelulusan Anda pada $schoolName Tahun Pelajaran $academicYear saat ini masih berstatus DITUNDA. Silakan segera menghubungi Wali Kelas, Wakil Kepala Sekolah Bidang Kurikulum, atau Tata Usaha untuk menyelesaikan kelengkapan yang diperlukan.',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  fontSize: 12,
                                  height: 1.45,
                                ),
                              ),
                              if (isPassed) ...[
                                const SizedBox(height: 14),
                                if (isBlocked)
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.22),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        const Icon(Icons.lock_outline_rounded, size: 16, color: Colors.white),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Pratinjau & Unduh SKL (Terkunci)',
                                          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: const Color(0xFF065F46),
                                        elevation: 2,
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                      onPressed: _showSklSheetPreviewDialog,
                                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18, color: Color(0xFF059669)),
                                      label: Text(
                                        'Lihat & Unduh SKL (PDF)',
                                        style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // KARTU INFORMASI & CATATAN SEKOLAH UNTUK STATUS TIDAK LULUS / DITUNDA
                        if (!isPassed) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: isFailed ? const Color(0xFFFECDD3) : const Color(0xFFFDE68A),
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: isFailed ? const Color(0xFFFFF1F2) : const Color(0xFFFFFBEB),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isFailed ? const Color(0xFFFECDD3) : const Color(0xFFFDE68A),
                                        ),
                                      ),
                                      child: Icon(
                                        isFailed ? Icons.error_outline_rounded : Icons.schedule_rounded,
                                        color: isFailed ? AppColors.danger : const Color(0xFFD97706),
                                        size: 22,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            isFailed
                                                ? 'Informasi Tindak Lanjut & Arahan Sekolah'
                                                : 'Informasi Penundaan Kelulusan',
                                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            isFailed
                                                ? 'Dokumen Surat Keterangan Lulus (SKL) tidak diterbitkan untuk status Tidak Lulus. Orang tua/wali dan siswa dimohon berkoordinasi dengan Wali Kelas dan Bagian Kurikulum sekolah.'
                                                : 'Dokumen Surat Keterangan Lulus (SKL) belum dapat diterbitkan selama status kelulusan masih Ditunda. Setelah persyaratan terpenuhi dan status ditetapkan menjadi Lulus, SKL dapat langsung diakses di menu ini.',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11.8, color: AppColors.textSecondary, height: 1.45),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (schoolNotes.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: isFailed ? const Color(0xFFFFF1F2) : const Color(0xFFFFFBEB),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isFailed ? const Color(0xFFFECDD3) : const Color(0xFFFDE68A),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Catatan Resmi Sekolah:',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: isFailed ? const Color(0xFF9F1239) : const Color(0xFF92400E),
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          schoolNotes,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 12,
                                            color: isFailed ? const Color(0xFF881337) : const Color(0xFF78350F),
                                            height: 1.4,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 2. KARTU PERINGATAN TUNGGAKAN PERPUSTAKAAN (JIKA TERKUNCI)
                        if (isBlockedLibrary) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: const Color(0xFFFCD34D), width: 1.5),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFFBEB),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: const Color(0xFFFDE68A)),
                                      ),
                                      child: const Icon(Icons.local_library_rounded, color: Color(0xFFB45309), size: 22),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF3C7),
                                              borderRadius: BorderRadius.circular(20),
                                            ),
                                            child: const Text(
                                              'TANGGUNGAN PERPUSTAKAAN SEKOLAH',
                                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF78350F)),
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            'Pemberitahuan Peminjaman Koleksi & Administrasi Denda',
                                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            _data?['library_block_reason']?.toString() ??
                                                'Akses SKL belum dapat dibuka karena masih memiliki tanggungan buku atau denda perpustakaan.',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (libArrears != null) ...[
                                  const Divider(height: 20, color: Color(0xFFFEF3C7)),
                                  if (libArrears['active_loans'] is List && (libArrears['active_loans'] as List).isNotEmpty) ...[
                                    Text(
                                      'Buku Koleksi Belum Dikembalikan (${(libArrears['active_loans'] as List).length}):',
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 11.5, color: const Color(0xFF78350F)),
                                    ),
                                    const SizedBox(height: 6),
                                    ...(libArrears['active_loans'] as List).whereType<Map<String, dynamic>>().map((b) => Container(
                                          margin: const EdgeInsets.only(bottom: 6),
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFFBEB),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: const Color(0xFFFDE68A)),
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(b['book_title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12)),
                                                    Text('Barcode: ${b['barcode'] ?? '-'}', style: GoogleFonts.jetBrainsMono(fontSize: 10.5, color: AppColors.textSecondary)),
                                                  ],
                                                ),
                                              ),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(6)),
                                                child: Text('Batas: ${b['due_date'] ?? '-'}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.danger)),
                                              ),
                                            ],
                                          ),
                                        )),
                                  ],
                                  if (libArrears['unpaid_fines'] is List && (libArrears['unpaid_fines'] as List).isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      'Denda Keterlambatan Tertunggak (${(libArrears['unpaid_fines'] as List).length}):',
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 11.5, color: const Color(0xFF78350F)),
                                    ),
                                    const SizedBox(height: 6),
                                    ...(libArrears['unpaid_fines'] as List).whereType<Map<String, dynamic>>().map((f) => Container(
                                          margin: const EdgeInsets.only(bottom: 6),
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFFBEB),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: const Color(0xFFFDE68A)),
                                          ),
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(child: Text(f['book_title']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontSize: 12))),
                                              Text(_formatRp(f['fine_amount']), style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.danger)),
                                            ],
                                          ),
                                        )),
                                  ],
                                ],
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFB45309),
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => const StudentLibraryScreen(initialTab: 3)),
                                    ),
                                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                                    label: const Text('Cek Status Perpustakaan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 3. KARTU PERINGATAN TUNGGAKAN KEUANGAN (JIKA TERKUNCI)
                        if (isBlockedFinance) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: const Color(0xFFFECDD3), width: 1.5),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF1F2),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: const Color(0xFFFECDD3)),
                                      ),
                                      child: const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 22),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Pemberitahuan Kewajiban Administrasi Keuangan',
                                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13.5),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            _data?['finance_block_reason']?.toString() ??
                                                'Akses SKL belum dapat dibuka karena masih terdapat tunggakan pembayaran. Silakan selesaikan di bagian Keuangan / Tata Usaha sekolah.',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (arrears != null) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF1F2),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: const Color(0xFFFECDD3)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('TOTAL TUNGGAKAN', style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                                        Text(
                                          _formatRp(arrears['total_arrears']),
                                          style: GoogleFonts.plusJakartaSans(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.danger),
                                        ),
                                        if ((double.tryParse('${arrears['spp_unpaid_amount'] ?? 0}') ?? 0) > 0) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            'Tunggakan SPP (${arrears['spp_unpaid_count'] ?? 0} Bulan): ${_formatRp(arrears['spp_unpaid_amount'])}',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                                          ),
                                          if ((arrears['spp_unpaid_months']?.toString() ?? '').isNotEmpty)
                                            Text('Bulan: ${arrears['spp_unpaid_months']}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
                                        ],
                                        if ((double.tryParse('${arrears['non_spp_unpaid_amount'] ?? 0}') ?? 0) > 0) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            'Tagihan Non-SPP: ${_formatRp(arrears['non_spp_unpaid_amount'])}',
                                            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold),
                                          ),
                                          if ((arrears['non_spp_details']?.toString() ?? '').isNotEmpty)
                                            Text('${arrears['non_spp_details']}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF059669),
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => const StudentFinanceScreen(initialTab: 0)),
                                    ),
                                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                                    label: const Text('Cek Tagihan Keuangan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 4. RINGKASAN IDENTITAS CALON LULUSAN (PERSIS WEB)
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
                                'IDENTITAS CALON LULUSAN',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: _buildIdentityField('Nama Lengkap', student?['name']?.toString() ?? '-')),
                                  const SizedBox(width: 12),
                                  Expanded(child: _buildIdentityField('Kelas / Peminatan', student?['class_name']?.toString() ?? 'Kelas XII', bold: false)),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: _buildIdentityField('NISN', student?['nisn']?.toString() ?? '-', mono: true)),
                                  const SizedBox(width: 12),
                                  Expanded(child: _buildIdentityField('NIS', student?['nis']?.toString() ?? '-', mono: true, bold: false)),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _buildIdentityField(
                                      'Nomor Dokumen SKL',
                                      isPassed
                                          ? (graduation?['skl_number']?.toString() ?? '-')
                                          : isDeferred
                                              ? 'Menunggu Penetapan'
                                              : 'Tidak Diterbitkan',
                                      mono: isPassed,
                                      valueColor: isPassed ? const Color(0xFF1B3B6F) : AppColors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: _buildIdentityField(
                                      'Tanggal Penetapan',
                                      _formatDateIndo(settings?['release_date']?.toString()),
                                      bold: false,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 5. KARTU RATA-RATA NILAI AKHIR (RINGKAS TANPA TOMBOL DUPLIKAT)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF1A2B4C), Color(0xFF121F38)],
                              begin: Alignment.bottomLeft,
                              end: Alignment.topRight,
                            ),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'ASESMEN SEKOLAH',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 0.8,
                                        color: const Color(0xFFBFDBFE),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Rata-Rata Nilai Akhir',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Skala Penilaian 0 - 100',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFFBFDBFE)),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                                ),
                                child: Text(
                                  avgScore > 0 ? avgScore.toStringAsFixed(2) : '-',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 30,
                                    fontWeight: FontWeight.w900,
                                    color: const Color(0xFF34D399),
                                    height: 1.05,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                  ),
      ),
    );
  }
}

/// Modal Pratinjau & Unduh PDF Lembar SKL Fleksibel (Auto-Fit lebar layar + Pinch-to-Zoom + Download PDF)
class _SklPreviewDialog extends StatefulWidget {
  final Map<String, dynamic> data;
  final String Function(String?) formatDateIndo;
  final VoidCallback? onDownloadSuccess;

  const _SklPreviewDialog({
    required this.data,
    required this.formatDateIndo,
    this.onDownloadSuccess,
  });

  @override
  State<_SklPreviewDialog> createState() => _SklPreviewDialogState();
}

class _SklPreviewDialogState extends State<_SklPreviewDialog> {
  // Lebar resmi kertas A4 (210mm pada 96 DPI ≈ 794px), 1:1 sama persis dengan SklSheetDocument.tsx Web
  static const double _sheetCanvasWidth = 794.0;
  static const double _sheetCanvasMinHeight = 1123.0;
  static const double _minScale = 1.0;
  static const double _maxScale = 3.0;

  final GlobalKey _sheetBoundaryKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();
  double _currentScale = 1.0;
  bool _isExporting = false;
  String? _statusNotice;
  bool _statusIsError = false;
  Timer? _noticeTimer;

  void _showModalNotice(String message, {bool isError = false}) {
    _noticeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _statusNotice = message;
      _statusIsError = isError;
    });
    _noticeTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() => _statusNotice = null);
      }
    });
  }

  String _buildPdfFileName() {
    final student = widget.data['student'] as Map<String, dynamic>? ?? {};
    final nisn = (student['nisn']?.toString() ?? '').trim();
    final nis = (student['nis']?.toString() ?? '').trim();
    final idPart = nisn.isNotEmpty ? nisn : (nis.isNotEmpty ? nis : 'siswa');
    final rawName = (student['name']?.toString() ?? 'SKL').trim();
    final cleanName = rawName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return 'SKL_${idPart}_${cleanName.isNotEmpty ? cleanName : 'dokumen'}.pdf';
  }

  Future<bool> _trackDownloadOnBackend() async {
    final student = widget.data['student'] as Map<String, dynamic>? ?? {};
    final studentId = student['id'];
    if (studentId == null) return false;

    final res = await ApiService.post(ApiEndpoints.studentSklTrackDownload, {
      'student_id': studentId,
    });
    if (res.statusCode == 403) {
      String msg = 'Akses unduh SKL terkunci karena masih memiliki kewajiban administrasi.';
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['error'] != null) {
          msg = decoded['error'].toString();
        }
      } catch (_) {}
      throw Exception(msg);
    }
    return res.statusCode == 200;
  }

  Future<Uint8List> _generateSklPdfBytes() async {
    await Future.delayed(const Duration(milliseconds: 50));
    final ctx = _sheetBoundaryKey.currentContext;
    final renderObj = ctx?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary) {
      throw Exception('Lembar SKL belum siap diproses. Silakan coba lagi.');
    }

    final ui.Image captured = await renderObj.toImage(pixelRatio: 2.2);
    final ByteData? byteData = await captured.toByteData(format: ui.ImageByteFormat.png);
    captured.dispose();
    if (byteData == null) {
      throw Exception('Gagal mengonversi lembar SKL ke gambar.');
    }

    final Uint8List pngBytes = byteData.buffer.asUint8List();
    final student = widget.data['student'] as Map<String, dynamic>? ?? {};
    final settings = widget.data['settings'] as Map<String, dynamic>? ?? {};

    final doc = pw.Document(
      title: 'Surat Keterangan Lulus - ${student['name'] ?? ''}',
      author: settings['school_name']?.toString() ?? 'Sekolah',
    );
    final memImage = pw.MemoryImage(pngBytes);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Container(
          width: PdfPageFormat.a4.width,
          height: PdfPageFormat.a4.height,
          color: PdfColors.white,
          alignment: pw.Alignment.topCenter,
          child: pw.Image(memImage, fit: pw.BoxFit.contain),
        ),
      ),
    );
    return await doc.save();
  }

  Future<void> _handleDownloadPdf() async {
    if (_isExporting) return;
    setState(() {
      _isExporting = true;
      _statusNotice = null;
    });
    try {
      final tracked = await _trackDownloadOnBackend();
      final pdfBytes = await _generateSklPdfBytes();
      final fileName = _buildPdfFileName();
      final notice = await PdfDownloadHelper.saveOrSharePdf(
        bytes: pdfBytes,
        fileName: fileName,
        documentLabel: 'Dokumen SKL',
      );
      _showModalNotice(notice);
      if (tracked) {
        widget.onDownloadSuccess?.call();
      }
    } catch (e) {
      _showModalNotice(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final s = _transformCtrl.value.getMaxScaleOnAxis();
    if ((s - _currentScale).abs() > 0.01 && mounted) {
      setState(() => _currentScale = s.clamp(_minScale, _maxScale));
    }
  }

  void _setZoom(double targetScale) {
    final clamped = targetScale.clamp(_minScale, _maxScale);
    if ((clamped - 1.0).abs() < 0.02) {
      _transformCtrl.value = Matrix4.identity();
      setState(() => _currentScale = 1.0);
    } else {
      final m = Matrix4.identity();
      m.setEntry(0, 0, clamped);
      m.setEntry(1, 1, clamped);
      m.setEntry(2, 2, 1.0);
      _transformCtrl.value = m;
      setState(() => _currentScale = clamped);
    }
  }

  Widget _buildTextLetterhead(Map<String, dynamic> settings, String logoUrl) {
    return Container(
      padding: const EdgeInsets.only(bottom: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF0F172A), width: 2.2)),
      ),
      child: Row(
        children: [
          if (logoUrl.isNotEmpty) ...[
            SizedBox(
              width: 62,
              height: 62,
              child: Image.network(logoUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              children: [
                Text(
                  (settings['header_title']?.toString() ?? 'PEMERINTAH PROVINSI BALI').toUpperCase(),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: const Color(0xFF334155)),
                ),
                Text(
                  (settings['header_subtitle']?.toString() ?? 'DINAS PENDIDIKAN KEPEMUDAAN DAN OLAHRAGA').toUpperCase(),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.bold, letterSpacing: 0.4, color: const Color(0xFF1E293B)),
                ),
                Text(
                  (settings['school_name']?.toString() ?? 'SMA NEGERI 4 SINGARAJA').toUpperCase(),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 16.5, fontWeight: FontWeight.w900, letterSpacing: 0.5, color: const Color(0xFF1A2B4C)),
                ),
                if ((settings['header_address']?.toString() ?? '').isNotEmpty)
                  Text(
                    settings['header_address'].toString(),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: const Color(0xFF475569)),
                  ),
                Text(
                  'NPSN: ${settings['npsn'] ?? '-'}',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.w500, color: const Color(0xFF64748B)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetBioRow(String label, String value, {bool bold = false, bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 195,
            child: Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF334155))),
          ),
          const SizedBox(
            width: 14,
            child: Text(':', style: TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
          ),
          Expanded(
            child: Text(
              value,
              style: mono
                  ? GoogleFonts.jetBrainsMono(fontSize: 11.5, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: const Color(0xFF0F172A))
                  : GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: const Color(0xFF0F172A)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tblCell(String text, {bool bold = false, TextAlign align = TextAlign.left, Color? color, double fontSize = 11}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(
        text,
        textAlign: align,
        style: GoogleFonts.plusJakartaSans(
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          color: color ?? const Color(0xFF0F172A),
        ),
      ),
    );
  }

  Widget _buildZoomBtn({required IconData icon, required String tooltip, VoidCallback? onPressed}) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: onPressed == null ? const Color(0xFFF1F5F9) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: Icon(icon, size: 17, color: onPressed == null ? const Color(0xFF94A3B8) : const Color(0xFF1A2B4C)),
        ),
      ),
    );
  }

  Widget _buildA4SheetContent() {
    final student = widget.data['student'] as Map<String, dynamic>? ?? {};
    final graduation = widget.data['graduation'] as Map<String, dynamic>? ?? {};
    final settings = widget.data['settings'] as Map<String, dynamic>? ?? {};
    final grouped = (widget.data['grouped_subjects'] is Map<String, dynamic>)
        ? widget.data['grouped_subjects'] as Map<String, dynamic>
        : <String, dynamic>{};

    final letterheadType = settings['letterhead_type']?.toString() ?? 'image';
    final rawLetterhead = settings['letterhead_url']?.toString() ?? '';
    final letterheadUrl = (letterheadType == 'image' && rawLetterhead.isNotEmpty)
        ? ApiEndpoints.resolveMediaUrl(rawLetterhead)
        : '';
    final logoUrl = ApiEndpoints.resolveMediaUrl(settings['logo_url']?.toString());
    final sigUrl = ApiEndpoints.resolveMediaUrl(settings['headmaster_signature']?.toString());
    final rawStudentPhoto = student['photo']?.toString() ?? '';
    final studentPhotoUrl = (rawStudentPhoto.isNotEmpty && rawStudentPhoto != '/sample_student_pasfoto.png')
        ? ApiEndpoints.resolveMediaUrl(rawStudentPhoto)
        : '';

    final schoolName = settings['school_name']?.toString() ?? 'SMA Negeri 4 Singaraja';
    final academicYear = settings['academic_year']?.toString() ?? '2026/2027';
    final openingText = settings['opening_text']?.toString().isNotEmpty == true
        ? settings['opening_text'].toString()
        : 'Yang bertanda tangan di bawah ini Kepala $schoolName menerangkan bahwa:';
    final closingRaw = settings['closing_text']?.toString().isNotEmpty == true
        ? settings['closing_text'].toString()
        : 'Surat Keterangan Lulus ini bersifat resmi dan berlaku sementara sampai diterbitkannya Ijazah Asli.';
    final closingText = closingRaw.replaceAll('{TAHUN}', academicYear);

    final avgVal = double.tryParse('${graduation['average_score'] ?? 0}') ?? 0;
    final hash = graduation['verification_hash']?.toString() ?? '';
    final effectiveHash = hash.isNotEmpty ? hash : 'preview_hash_validasi_resmi_sman4';
    final apiUri = Uri.tryParse(ApiEndpoints.baseUrl);
    final verifyUrl = (apiUri != null && apiUri.host.isNotEmpty)
        ? '${apiUri.scheme}://${apiUri.host}:3000/verify-skl/$effectiveHash'
        : '/verify-skl/$effectiveHash';

    final sigPosition = (settings['signature_position']?.toString() ?? 'right').trim().toLowerCase();
    final marginTopVal = double.tryParse('${settings['signature_margin_top'] ?? 16}') ?? 16.0;
    final overlapPx = double.tryParse('${settings['stamp_overlap_px'] ?? 28}') ?? 28.0;
    final showPhoto = settings['show_student_photo'] != false;
    final showSig = settings['show_signature_image'] != false && sigUrl.isNotEmpty;
    final showQr = settings['show_qr_code'] != false;

    int rowCounter = 1;
    final tableRows = <TableRow>[
      TableRow(
        decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
        children: [
          _tblCell('No', bold: true, align: TextAlign.center),
          _tblCell('Mata Pelajaran', bold: true),
          _tblCell('Nilai (Skala 100)', bold: true, align: TextAlign.center),
        ],
      ),
    ];

    for (final entry in grouped.entries) {
      final list = (entry.value is List) ? entry.value : const [];
      tableRows.add(
        TableRow(
          decoration: const BoxDecoration(color: Color(0xFFF3F5F9)),
          children: [
            _tblCell('', bold: true),
            _tblCell(entry.key.toUpperCase(), bold: true, color: const Color(0xFF1A2B4C), fontSize: 10.5),
            _tblCell('', bold: true),
          ],
        ),
      );
      for (final item in list) {
        final m = item is Map<String, dynamic> ? item : <String, dynamic>{};
        final subjName = m['name']?.toString() ?? m['subject_name']?.toString() ?? '-';
        final scoreNum = double.tryParse('${m['score'] ?? m['final_score'] ?? 0}') ?? 0;
        tableRows.add(
          TableRow(
            children: [
              _tblCell('${rowCounter++}', align: TextAlign.center, color: AppColors.textSecondary),
              _tblCell(subjName),
              _tblCell(scoreNum > 0 ? scoreNum.toStringAsFixed(1) : '-', bold: true, align: TextAlign.center),
            ],
          ),
        );
      }
    }

    tableRows.add(
      TableRow(
        decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
        children: [
          _tblCell('', bold: true),
          _tblCell('RATA-RATA NILAI', bold: true, align: TextAlign.right),
          _tblCell(avgVal > 0 ? avgVal.toStringAsFixed(2) : '-', bold: true, align: TextAlign.center, fontSize: 11.5),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: RepaintBoundary(
        key: _sheetBoundaryKey,
        child: Container(
          width: _sheetCanvasWidth,
          constraints: const BoxConstraints(minHeight: _sheetCanvasMinHeight),
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Kop Surat (Lebar Penuh A4)
          if (letterheadUrl.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: Image.network(
                letterheadUrl,
                width: double.infinity,
                fit: BoxFit.fitWidth,
                errorBuilder: (_, __, ___) => _buildTextLetterhead(settings, logoUrl),
              ),
            )
          else
            _buildTextLetterhead(settings, logoUrl),

          const SizedBox(height: 14),

          // 2. Judul & Nomor SKL
          Center(
            child: Column(
              children: [
                Text(
                  'SURAT KETERANGAN LULUS',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    decoration: TextDecoration.underline,
                    decorationThickness: 1.6,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Nomor : ${graduation['skl_number'] ?? '-'}',
                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF334155)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. Teks Pembuka
          Text(
            openingText,
            textAlign: TextAlign.justify,
            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, height: 1.45, color: const Color(0xFF1E293B)),
          ),
          const SizedBox(height: 10),

          // 4. Biodata Siswa
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Column(
              children: [
                _sheetBioRow('Nama Lengkap', (student['name']?.toString() ?? '-').toUpperCase(), bold: true),
                _sheetBioRow(
                  'Tempat, Tanggal Lahir',
                  '${student['birth_place'] ?? '-'}, ${widget.formatDateIndo(student['birthday']?.toString())}',
                ),
                _sheetBioRow('Nomor Induk Siswa (NIS)', student['nis']?.toString() ?? '-'),
                _sheetBioRow('Nomor Induk Siswa Nasional (NISN)', student['nisn']?.toString() ?? '-', mono: true, bold: true),
                _sheetBioRow('Kelas / Program Peminatan', student['class_name']?.toString() ?? 'Kelas XII'),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 5. Status Kelulusan Resmi
          Center(
            child: Column(
              children: [
                Text(
                  'Berdasarkan kriteria kelulusan peserta didik yang ditetapkan oleh satuan pendidikan, yang bersangkutan dinyatakan:',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF334155), height: 1.45),
                ),
                const SizedBox(height: 6),
                Text(
                  (graduation['status']?.toString() ?? 'LULUS').toUpperCase(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 3.5,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Dari Satuan Pendidikan $schoolName Tahun Pelajaran $academicYear',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF334155)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 6. Tabel Nilai
          Text(
            'Daftar Nilai Ujian / Asesmen Akhir Sekolah:',
            style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF1E293B)),
          ),
          const SizedBox(height: 6),
          Table(
            border: TableBorder.all(color: const Color(0xFFCBD5E1), width: 0.9),
            columnWidths: const {
              0: FixedColumnWidth(42),
              1: FlexColumnWidth(),
              2: FixedColumnWidth(116),
            },
            children: tableRows,
          ),
          const SizedBox(height: 12),

          // 7. Teks Penutup
          Text(
            closingText,
            textAlign: TextAlign.justify,
            style: GoogleFonts.plusJakartaSans(fontSize: 10.5, height: 1.4, color: const Color(0xFF334155)),
          ),
          SizedBox(height: marginTopVal.clamp(8.0, 64.0)),

          // 8. Footer A4 (1:1 SklSheetDocument.tsx): QR Code Verifikasi + Pas Foto 3x4cm + Scan TTD/Stempel 4cm Overlap
          Builder(
            builder: (_) {
              final qrBlock = showQr
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: QrImageView(
                            data: verifyUrl,
                            version: QrVersions.auto,
                            size: 64,
                            padding: const EdgeInsets.all(2),
                            backgroundColor: Colors.white,
                            eyeStyle: const QrEyeStyle(
                              eyeShape: QrEyeShape.square,
                              color: Color(0xFF0F172A),
                            ),
                            dataModuleStyle: const QrDataModuleStyle(
                              dataModuleShape: QrDataModuleShape.square,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 205),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 11),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Dokumen Sah Terverifikasi',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      color: const Color(0xFF334155),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Pindai QR Code untuk memvalidasi keaslian dokumen pada sistem $schoolName.',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 9,
                                  color: const Color(0xFF64748B),
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Hash: ${effectiveHash.length > 16 ? '${effectiveHash.substring(0, 16)}...' : effectiveHash}',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 8.5,
                                  color: const Color(0xFF94A3B8),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : const SizedBox.shrink();

              // Dimensi fisik 1:1 Web (96 DPI): 3cm = 113.4px, 4cm = 151.2px, 24.5mm = 92.6px, 58mm = 219.2px
              const double photoW = 113.4;
              const double photoH = 151.2;
              const double sigH = 151.2;
              const double textMinW = 219.2;
              final double sigLeft = showPhoto ? (92.6 - overlapPx) : (-overlapPx);

              final signatureUnit = Stack(
                clipBehavior: Clip.none,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showPhoto)
                        Container(
                          width: photoW,
                          height: photoH,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            border: Border.all(color: const Color(0xFF94A3B8)),
                            borderRadius: BorderRadius.circular(1),
                          ),
                          child: studentPhotoUrl.isNotEmpty
                              ? Image.network(
                                  studentPhotoUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.person_rounded, size: 38, color: AppColors.textMuted),
                                )
                              : const Icon(Icons.person_rounded, size: 38, color: AppColors.textMuted),
                        ),
                      Container(
                        height: photoH,
                        constraints: const BoxConstraints(minWidth: textMinW),
                        padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 82,
                                      child: Text(
                                        'Dikeluarkan di',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF1E293B)),
                                      ),
                                    ),
                                    const SizedBox(width: 10, child: Text(':', style: TextStyle(fontSize: 11, color: Color(0xFF1E293B)))),
                                    Text(
                                      settings['issued_at_city']?.toString() ?? 'Kab. Buleleng',
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF0F172A)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 82,
                                      child: Text(
                                        'Pada tanggal',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF1E293B)),
                                      ),
                                    ),
                                    const SizedBox(width: 10, child: Text(':', style: TextStyle(fontSize: 11, color: Color(0xFF1E293B)))),
                                    Text(
                                      widget.formatDateIndo(settings['release_date']?.toString()),
                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF0F172A)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  settings['headmaster_name']?.toString() ?? 'Kepala Sekolah',
                                  softWrap: false,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    decoration: TextDecoration.underline,
                                    color: const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'NIP. ${settings['headmaster_nip'] ?? '-'}',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: const Color(0xFF1E293B)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  // Scan Tanda Tangan & Stempel Kepala Sekolah (Tinggi 4cm / 151.2px, Overlap persis Web)
                  if (showSig)
                    Positioned(
                      left: sigLeft,
                      top: -1.9,
                      height: sigH,
                      child: IgnorePointer(
                        child: Image.network(
                          sigUrl,
                          height: sigH,
                          fit: BoxFit.fitHeight,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                ],
              );

              if (sigPosition == 'left') {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [signatureUnit, qrBlock],
                );
              }
              if (sigPosition == 'center') {
                return SizedBox(
                  width: double.infinity,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    clipBehavior: Clip.none,
                    children: [
                      if (showQr)
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: qrBlock,
                        ),
                      Center(child: signatureUnit),
                    ],
                  ),
                );
              }
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [qrBlock, signatureUnit],
              );
            },
          ),
        ],
      ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final student = widget.data['student'] as Map<String, dynamic>? ?? {};
    final screen = MediaQuery.sizeOf(context);
    final isWide = screen.width >= 600;
    final horizontalInset = isWide ? 24.0 : 8.0;
    final verticalInset = isWide ? 18.0 : 12.0;
    final dialogWidth = (screen.width - (horizontalInset * 2)).clamp(300.0, 920.0);
    final dialogHeight = (screen.height - (verticalInset * 2)).clamp(420.0, screen.height * 0.94);
    final isZoomed = _currentScale > 1.02;

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(horizontal: horizontalInset, vertical: verticalInset),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: dialogWidth,
        height: dialogHeight,
        child: Column(
          children: [
            // Header Modal
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF1A2B4C), Color(0xFF121F38)]),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.verified_user_rounded, color: Color(0xFF34D399), size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pratinjau SKL Resmi',
                          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        Text(
                          '${student['name'] ?? '-'} (${student['class_name'] ?? 'Kelas XII'})',
                          style: GoogleFonts.plusJakartaSans(color: const Color(0xFFBFDBFE), fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 21),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),

            // Toolbar Zoom & Fit (Fleksibel di HP maupun Tablet)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: const BoxDecoration(
                color: Color(0xFFF3F5F9),
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pinch_outlined, size: 15, color: Color(0xFF64748B)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Format A4 • Cubit layar atau pakai tombol zoom',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF475569), fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildZoomBtn(
                    icon: Icons.remove_rounded,
                    tooltip: 'Perkecil',
                    onPressed: _currentScale > _minScale + 0.02 ? () => _setZoom(_currentScale - 0.25) : null,
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => _setZoom(1.0),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: isZoomed ? const Color(0xFFEFF6FF) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: isZoomed ? const Color(0xFF3B82F6) : const Color(0xFFCBD5E1)),
                      ),
                      child: Text(
                        isZoomed ? '${(_currentScale * 100).round()}%' : 'Pas',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF1A2B4C),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _buildZoomBtn(
                    icon: Icons.add_rounded,
                    tooltip: 'Perbesar',
                    onPressed: _currentScale < _maxScale - 0.02 ? () => _setZoom(_currentScale + 0.25) : null,
                  ),
                ],
              ),
            ),

            // Area Dokumen SKL Fleksibel (Auto-Fit Lebar + Pinch-to-Zoom)
            Expanded(
              child: Container(
                width: double.infinity,
                color: const Color(0xFFCBD5E1),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final pad = isWide ? 16.0 : 8.0;
                    final fitWidth = (constraints.maxWidth - (pad * 2)).clamp(240.0, 820.0);
                    return InteractiveViewer(
                      transformationController: _transformCtrl,
                      minScale: _minScale,
                      maxScale: _maxScale,
                      panEnabled: isZoomed,
                      scaleEnabled: true,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.all(pad),
                        child: Center(
                          child: SizedBox(
                            width: fitWidth,
                            child: FittedBox(
                              fit: BoxFit.fitWidth,
                              alignment: Alignment.topCenter,
                              child: MediaQuery(
                                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                                child: _buildA4SheetContent(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

            // Notifikasi Status Unduhan (Tampil langsung di depan di dalam modal, tidak tertutup modal)
            if (_statusNotice != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _statusIsError ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5),
                  border: Border(
                    top: BorderSide(
                      color: _statusIsError ? const Color(0xFFFECACA) : const Color(0xFFA7F3D0),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _statusIsError ? Icons.error_outline_rounded : Icons.check_circle_rounded,
                      size: 18,
                      color: _statusIsError ? AppColors.danger : AppColors.success,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusNotice!,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _statusIsError ? const Color(0xFF991B1B) : const Color(0xFF065F46),
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() => _statusNotice = null),
                      child: Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: _statusIsError ? const Color(0xFF991B1B) : const Color(0xFF065F46),
                      ),
                    ),
                  ],
                ),
              ),

            // Footer Modal: Tombol Download SKL (PDF)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFF059669).withValues(alpha: 0.55),
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                  ),
                  onPressed: _isExporting ? null : _handleDownloadPdf,
                  icon: _isExporting
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                        )
                      : const Icon(Icons.download_rounded, size: 19),
                  label: Text(
                    _isExporting ? 'Memproses PDF...' : 'Download SKL (PDF)',
                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
