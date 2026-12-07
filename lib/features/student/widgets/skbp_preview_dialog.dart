import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/constants/api_endpoints.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/pdf_download_helper.dart';

/// Modal Pratinjau & Download PDF Surat Keterangan Bebas Perpustakaan (SKBP)
/// 100% sinkron dengan SkbpDocumentSheet pada perpustakaan/src/app/bebas-pustaka/page.tsx Web
class SkbpPreviewDialog extends StatefulWidget {
  final Map<String, dynamic> clearanceData;

  const SkbpPreviewDialog({
    super.key,
    required this.clearanceData,
  });

  @override
  State<SkbpPreviewDialog> createState() => _SkbpPreviewDialogState();
}

class _SkbpPreviewDialogState extends State<SkbpPreviewDialog> {
  static const Color _amberPrimary = Color(0xFFB45309);
  static const Color _amberDark = Color(0xFF92400E);
  static const double _sheetCanvasWidth = 794.0; // Lebar resmi A4 (210mm pada 96 DPI)
  static const double _minScale = 1.0;
  static const double _maxScale = 3.0;

  final GlobalKey _sheetBoundaryKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();
  double _currentScale = 1.0;
  bool _isExporting = false;
  bool _letterheadError = false;
  String? _statusNotice;
  bool _statusIsError = false;
  Timer? _noticeTimer;
  Uint8List? _decodedLibrarianSig;
  Uint8List? _decodedHeadmasterSig;

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_onTransformChanged);
    _prepareBase64Signatures();
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _prepareBase64Signatures() {
    final cert = widget.clearanceData['certificate_data'] as Map<String, dynamic>? ?? {};
    final school = widget.clearanceData['school'] as Map<String, dynamic>? ?? {};
    final rawLibSig = (cert['librarian_signature']?.toString() ?? '').trim();
    if (rawLibSig.startsWith('data:image') && rawLibSig.contains(',')) {
      try {
        _decodedLibrarianSig = base64Decode(rawLibSig.split(',').last.trim());
      } catch (_) {}
    }
    final rawHmSig = (cert['headmaster_signature']?.toString() ?? school['headmaster_signature']?.toString() ?? '').trim();
    if (rawHmSig.startsWith('data:image') && rawHmSig.contains(',')) {
      try {
        _decodedHeadmasterSig = base64Decode(rawHmSig.split(',').last.trim());
      } catch (_) {}
    }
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

  void _showModalNotice(String message, {bool isError = false}) {
    _noticeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _statusNotice = message;
      _statusIsError = isError;
    });
    _noticeTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _statusNotice = null);
    });
  }

  String _buildPdfFileName() {
    final student = widget.clearanceData['student'] as Map<String, dynamic>? ?? {};
    final nisn = (student['nisn']?.toString() ?? '').trim();
    final nis = (student['nis']?.toString() ?? '').trim();
    final idPart = (nisn.isNotEmpty && nisn != '-')
        ? nisn
        : ((nis.isNotEmpty && nis != '-') ? nis : '${student['id'] ?? 'siswa'}');
    final rawName = (student['name']?.toString() ?? 'siswa').trim();
    final cleanName = rawName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return 'SKBP_${idPart}_${cleanName.isNotEmpty ? cleanName : 'dokumen'}.pdf';
  }

  Future<Uint8List> _generateSkbpPdfBytes() async {
    await Future.delayed(const Duration(milliseconds: 50));
    final renderObj = _sheetBoundaryKey.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary) {
      throw Exception('Lembar SKBP belum siap diproses. Silakan coba lagi.');
    }

    final ui.Image captured = await renderObj.toImage(pixelRatio: 2.5);
    final ByteData? byteData = await captured.toByteData(format: ui.ImageByteFormat.png);
    captured.dispose();
    if (byteData == null) {
      throw Exception('Gagal mengonversi lembar SKBP ke gambar.');
    }

    final Uint8List pngBytes = byteData.buffer.asUint8List();
    final student = widget.clearanceData['student'] as Map<String, dynamic>? ?? {};
    final school = widget.clearanceData['school'] as Map<String, dynamic>? ?? {};

    final doc = pw.Document(
      title: 'Surat Keterangan Bebas Perpustakaan - ${student['name'] ?? ''}',
      author: school['school_name']?.toString() ?? 'Perpustakaan Sekolah',
    );
    final memImage = pw.MemoryImage(pngBytes);

    // Format resmi setengah kertas A4 (A5 landscape pada lembar A4, margin 10mm persis cetak Web)
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(10 * PdfPageFormat.mm),
        build: (_) => pw.Container(
          width: double.infinity,
          color: PdfColors.white,
          alignment: pw.Alignment.topCenter,
          child: pw.Image(memImage, fit: pw.BoxFit.fitWidth),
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
      final pdfBytes = await _generateSkbpPdfBytes();
      final fileName = _buildPdfFileName();
      final notice = await PdfDownloadHelper.saveOrSharePdf(
        bytes: pdfBytes,
        fileName: fileName,
        documentLabel: 'Suket Bebas Perpustakaan',
      );
      _showModalNotice(notice);
    } catch (e) {
      _showModalNotice(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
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
          child: Icon(icon, size: 17, color: onPressed == null ? const Color(0xFF94A3B8) : _amberDark),
        ),
      ),
    );
  }

  Widget _buildTextLetterhead(Map<String, dynamic> school, String logoUrl) {
    final schoolName = (school['school_name']?.toString() ?? 'SMA NEGERI 4 SINGARAJA').toUpperCase();
    final address = school['address']?.toString() ?? 'Jl. Melati, Kelurahan Banjar Jawa, Buleleng, Bali';
    final npsn = school['npsn']?.toString() ?? '-';
    final accr = school['accreditation']?.toString() ?? 'A';

    return Container(
      padding: const EdgeInsets.only(bottom: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.black, width: 2.5)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            height: 58,
            child: logoUrl.isNotEmpty
                ? Image.network(logoUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.menu_book_rounded, size: 32, color: Color(0xFF44403C)))
                : const Icon(Icons.menu_book_rounded, size: 32, color: Color(0xFF44403C)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              children: [
                Text(
                  'PEMERINTAH PROVINSI BALI',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.merriweather(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1.0, color: const Color(0xFF1F2937)),
                ),
                Text(
                  'DINAS PENDIDIKAN KEPEMUDAAN DAN OLAHRAGA',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.merriweather(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: const Color(0xFF1F2937)),
                ),
                const SizedBox(height: 1),
                Text(
                  schoolName,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.merriweather(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.black),
                ),
                Text(
                  'UNIT PELAKSANA TEKNIS (UPT) PERPUSTAKAAN WIDYA PUSTAKA',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.merriweather(fontSize: 10.5, fontWeight: FontWeight.w700, color: const Color(0xFF111827)),
                ),
                const SizedBox(height: 2),
                Text(
                  '$address • NPSN: $npsn • Akreditasi: $accr',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.merriweather(fontSize: 9.5, color: const Color(0xFF374151)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 58),
        ],
      ),
    );
  }

  Widget _bioItem(String label, String value, {bool mono = false, bool bold = true}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w500, color: const Color(0xFF4B5563)),
            ),
          ),
          const SizedBox(width: 10, child: Text(':', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF374151)))),
          Expanded(
            child: Text(
              value.isNotEmpty ? value : '-',
              style: mono
                  ? GoogleFonts.robotoMono(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF030712))
                  : GoogleFonts.inter(fontSize: 11.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: const Color(0xFF030712)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignatureImage({
    required Uint8List? memoryBytes,
    required String networkUrl,
    required double height,
  }) {
    if (memoryBytes != null) {
      return Image.memory(
        memoryBytes,
        height: height,
        fit: BoxFit.fitHeight,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }
    if (networkUrl.isNotEmpty) {
      return Image.network(
        networkUrl,
        height: height,
        fit: BoxFit.fitHeight,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildSkbpDocumentSheet() {
    final student = widget.clearanceData['student'] as Map<String, dynamic>? ?? {};
    final school = widget.clearanceData['school'] as Map<String, dynamic>? ?? {};
    final cert = widget.clearanceData['certificate_data'] as Map<String, dynamic>? ?? {};

    final schoolName = school['school_name']?.toString() ?? 'SMA Negeri 4 Singaraja';
    final regency = school['regency']?.toString() ?? 'Buleleng';
    final province = school['province']?.toString() ?? 'Bali';

    final rawLetterhead = (school['letterhead']?.toString() ?? '').trim();
    final letterheadUrl = rawLetterhead.isNotEmpty
        ? ApiEndpoints.resolveMediaUrl(rawLetterhead)
        : ApiEndpoints.resolveMediaUrl('/static/uploads/school_letterhead_1791255670_0bd00d.png');
    final logoUrl = ApiEndpoints.resolveMediaUrl(school['logo_url']?.toString());

    final rawHmSig = (cert['headmaster_signature']?.toString() ?? school['headmaster_signature']?.toString() ?? '').trim();
    final headmasterSigUrl = rawHmSig.startsWith('data:image') ? '' : ApiEndpoints.resolveMediaUrl(rawHmSig);

    final rawLibSig = (cert['librarian_signature']?.toString() ?? '').trim();
    final librarianSigUrl = rawLibSig.startsWith('data:image') ? '' : ApiEndpoints.resolveMediaUrl(rawLibSig);

    final letterNumber = cert['letter_number']?.toString() ?? '421.3/SKBP/PERPUS/2026/0001';
    final issueDate = cert['issue_date']?.toString() ?? '-';
    final headmasterName = cert['headmaster_name']?.toString() ?? school['principal_name']?.toString() ?? 'Kepala Sekolah';
    final headmasterNip = cert['headmaster_nip']?.toString() ?? school['nip_principal']?.toString() ?? '';
    final headLibrarian = cert['head_librarian']?.toString() ?? 'Kepala Perpustakaan';
    final headLibrarianNip = cert['head_librarian_nip']?.toString() ?? '';
    final statusStatement = cert['status_statement']?.toString() ??
        'Dinyatakan telah BEBAS dari segala tanggungan peminjaman buku koleksi dan administrasi denda di Unit Perpustakaan Sekolah.';

    final serifBody = GoogleFonts.merriweather(fontSize: 11.5, height: 1.5, color: const Color(0xFF111827));

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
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
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. KOP SURAT RESMI
              if (letterheadUrl.isNotEmpty && !_letterheadError)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 112),
                    child: Image.network(
                      letterheadUrl,
                      width: double.infinity,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && !_letterheadError) setState(() => _letterheadError = true);
                        });
                        return _buildTextLetterhead(school, logoUrl);
                      },
                    ),
                  ),
                )
              else
                _buildTextLetterhead(school, logoUrl),

              const SizedBox(height: 12),

              // 2. JUDUL SURAT KETERANGAN & NOMOR
              Center(
                child: Column(
                  children: [
                    Text(
                      'SURAT KETERANGAN BEBAS PERPUSTAKAAN (SKBP)',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.merriweather(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        decoration: TextDecoration.underline,
                        decorationThickness: 1.5,
                        color: Colors.black,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Nomor: $letterNumber',
                      style: GoogleFonts.robotoMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.3,
                        color: const Color(0xFF374151),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. PARAGRAF PEMBUKA
              Text(
                'Kepala Unit Pelaksana Teknis (UPT) Perpustakaan bersama Kepala Sekolah $schoolName, '
                'Kabupaten $regency, Provinsi $province, dengan ini menerangkan dengan sesungguhnya bahwa:',
                textAlign: TextAlign.justify,
                style: serifBody,
              ),
              const SizedBox(height: 10),

              // 4. BIODATA SISWA 2 KOLOM COMPACT (persis Web)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAFAF9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE7E5E4)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 6,
                      child: Column(
                        children: [
                          _bioItem('Nama Siswa', student['name']?.toString() ?? '-', bold: true),
                          _bioItem('Kelas / Rombel', student['class_name']?.toString() ?? '-', bold: false),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 4,
                      child: Column(
                        children: [
                          _bioItem('NISN', student['nisn']?.toString() ?? '-', mono: true),
                          _bioItem('NIS', student['nis']?.toString() ?? '-', mono: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // 5. PERNYATAAN BEBAS PUSTAKA & PENUTUP
              Text(statusStatement, textAlign: TextAlign.justify, style: serifBody),
              const SizedBox(height: 6),
              Text(
                'Surat keterangan ini diterbitkan secara sah sebagai bukti pemenuhan syarat kelengkapan administrasi '
                'akademik, kenaikan kelas, dan pengambilan dokumen kelulusan siswa.',
                textAlign: TextAlign.justify,
                style: serifBody,
              ),
              const SizedBox(height: 14),

              // 6. DUA TANDA TANGAN: KEPALA SEKOLAH (KIRI, 4CM) & KEPALA PERPUSTAKAAN (KANAN, 3.2CM)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // SISI KIRI: KEPALA SEKOLAH
                  Expanded(
                    child: SizedBox(
                      height: 162,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.topCenter,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                children: [
                                  Text(
                                    'Mengetahui,',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.merriweather(fontSize: 11, color: const Color(0xFF374151), height: 1.3),
                                  ),
                                  Text(
                                    'Kepala $schoolName',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.merriweather(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFF111827), height: 1.3),
                                  ),
                                ],
                              ),
                              Column(
                                children: [
                                  Text(
                                    headmasterName,
                                    textAlign: TextAlign.center,
                                    softWrap: false,
                                    style: GoogleFonts.merriweather(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      decoration: TextDecoration.underline,
                                      color: const Color(0xFF030712),
                                    ),
                                  ),
                                  if (headmasterNip.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'NIP. $headmasterNip',
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.robotoMono(fontSize: 10, color: const Color(0xFF4B5563)),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          // Scan Cap & TTD Kepsek (tinggi 4cm ≈ 151px, persis Web)
                          if (_decodedHeadmasterSig != null || headmasterSigUrl.isNotEmpty)
                            Positioned(
                              top: 4,
                              height: 151.0,
                              child: IgnorePointer(
                                child: Transform.translate(
                                  offset: const Offset(10, 0),
                                  child: _buildSignatureImage(
                                    memoryBytes: _decodedHeadmasterSig,
                                    networkUrl: headmasterSigUrl,
                                    height: 151.0,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 24),

                  // SISI KANAN: KEPALA UNIT PERPUSTAKAAN
                  Expanded(
                    child: SizedBox(
                      height: 162,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.topCenter,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                children: [
                                  Text(
                                    'Singaraja, $issueDate',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.merriweather(fontSize: 11, color: const Color(0xFF374151), height: 1.3),
                                  ),
                                  Text(
                                    'Kepala Unit Perpustakaan,',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.merriweather(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFF111827), height: 1.3),
                                  ),
                                ],
                              ),
                              Column(
                                children: [
                                  Text(
                                    headLibrarian,
                                    textAlign: TextAlign.center,
                                    softWrap: false,
                                    style: GoogleFonts.merriweather(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      decoration: TextDecoration.underline,
                                      color: const Color(0xFF030712),
                                    ),
                                  ),
                                  if (headLibrarianNip.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'NIP. $headLibrarianNip',
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.robotoMono(fontSize: 10, color: const Color(0xFF4B5563)),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          // Scan TTD Kepala Perpustakaan (tinggi 3.2cm ≈ 121px, support Base64 & URL, persis Web)
                          if (_decodedLibrarianSig != null || librarianSigUrl.isNotEmpty)
                            Positioned(
                              top: 12,
                              height: 121.0,
                              child: IgnorePointer(
                                child: _buildSignatureImage(
                                  memoryBytes: _decodedLibrarianSig,
                                  networkUrl: librarianSigUrl,
                                  height: 121.0,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // 7. FOOTER VERIFIKASI SISTEM
              Container(
                padding: const EdgeInsets.only(top: 8),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'ID Dokumen SKBP: $letterNumber',
                      style: GoogleFonts.robotoMono(fontSize: 9, color: const Color(0xFF9CA3AF)),
                    ),
                    Text(
                      'Verifikasi Sistem Terpadu E-Library & SIAKAD',
                      style: GoogleFonts.robotoMono(fontSize: 9, color: const Color(0xFF9CA3AF)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final student = widget.clearanceData['student'] as Map<String, dynamic>? ?? {};
    final screen = MediaQuery.sizeOf(context);
    final isWide = screen.width >= 600;
    final hInset = isWide ? 24.0 : 8.0;
    final vInset = isWide ? 20.0 : 14.0;
    final dialogW = (screen.width - (hInset * 2)).clamp(300.0, 900.0);
    final dialogH = (screen.height - (vInset * 2)).clamp(420.0, screen.height * 0.92);
    final isZoomed = _currentScale > 1.02;

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(horizontal: hInset, vertical: vInset),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: dialogW,
        height: dialogH,
        child: Column(
          children: [
            // Header Modal
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [_amberDark, _amberPrimary]),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.verified_user_rounded, color: Color(0xFFFDE68A), size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pratinjau Suket Bebas Perpustakaan',
                          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.8),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${student['name'] ?? '-'} (${student['class_name'] ?? '-'}) • SKBP Resmi',
                          style: GoogleFonts.plusJakartaSans(color: const Color(0xFFFEF3C7), fontSize: 11),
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

            // Toolbar Zoom & Fit
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: const BoxDecoration(
                color: Color(0xFFFFFBEB),
                border: Border(bottom: BorderSide(color: Color(0xFFFDE68A))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pinch_outlined, size: 15, color: _amberDark),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Format SKBP Resmi • Cubit layar atau pakai tombol zoom',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: _amberDark, fontWeight: FontWeight.w600),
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
                        color: isZoomed ? const Color(0xFFFEF3C7) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: isZoomed ? _amberPrimary : const Color(0xFFCBD5E1)),
                      ),
                      child: Text(
                        isZoomed ? '${(_currentScale * 100).round()}%' : 'Pas',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: _amberDark),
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

            // Area Pratinjau Lembar SKBP Fleksibel (Auto-Fit + Pinch-to-Zoom)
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
                                child: _buildSkbpDocumentSheet(),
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

            // Notifikasi Inline Di Dalam Modal (Tidak Tertutup Overlay)
            if (_statusNotice != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _statusIsError ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5),
                  border: Border(
                    top: BorderSide(color: _statusIsError ? const Color(0xFFFECACA) : const Color(0xFFA7F3D0)),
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

            // Footer Modal: Tombol Download SKBP (PDF)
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
                    _isExporting ? 'Memproses PDF...' : 'Download Suket Bebas Perpus (PDF)',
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
