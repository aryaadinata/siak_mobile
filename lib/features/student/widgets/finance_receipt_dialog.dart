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

/// Modal Pratinjau & Download PDF Kwitansi Pembayaran Resmi (Sipanda)
/// Sinkron dengan PrintPreviewModal & format cetak PDF Web keuangan/src/app/riwayat/page.tsx
class FinanceReceiptDialog extends StatefulWidget {
  final Map<String, dynamic> receiptData;
  final Map<String, dynamic>? schoolProfile;

  const FinanceReceiptDialog({
    super.key,
    required this.receiptData,
    this.schoolProfile,
  });

  @override
  State<FinanceReceiptDialog> createState() => _FinanceReceiptDialogState();
}

class _FinanceReceiptDialogState extends State<FinanceReceiptDialog> {
  static const Color _emeraldPrimary = Color(0xFF059669);
  static const Color _emeraldDark = Color(0xFF047857);
  static const double _sheetCanvasWidth = 794.0; // Lebar resmi A4 (210mm pada 96 DPI)
  static const double _minScale = 1.0;
  static const double _maxScale = 3.0;

  static const List<String> _bulanId = [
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

  final GlobalKey _sheetBoundaryKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();
  double _currentScale = 1.0;
  bool _isExporting = false;
  bool _sigImageError = false;
  String? _statusNotice;
  bool _statusIsError = false;
  Timer? _noticeTimer;
  Uint8List? _decodedTreasurerSig;
  Uint8List? _decodedLogoBytes;

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_onTransformChanged);
    _prepareBase64Assets();
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _trx {
    final nested = widget.receiptData['transaksi'];
    if (nested is Map<String, dynamic>) return nested;
    return widget.receiptData;
  }

  Map<String, dynamic> get _setting {
    final s = widget.receiptData['setting'];
    if (s is Map<String, dynamic>) return s;
    return {};
  }

  List<Map<String, dynamic>> get _items {
    final raw = widget.receiptData['items'];
    if (raw is List) {
      final parsed = raw.whereType<Map<String, dynamic>>().toList();
      if (parsed.isNotEmpty) return parsed;
    }
    return [
      {
        'id': _trx['id'] ?? 1,
        'item_name': (_trx['catatan']?.toString().trim().isNotEmpty == true)
            ? _trx['catatan'].toString().trim()
            : 'Pembayaran Administrasi SPP Siswa',
        'nominal_akhir': _asDouble(_trx['total_bayar'] ?? widget.receiptData['total_bayar']),
        'potongan': 0.0,
      },
    ];
  }

  void _prepareBase64Assets() {
    final rawSig = (_setting['ttd_bendahara']?.toString() ?? '').trim();
    if (rawSig.startsWith('data:image') && rawSig.contains(',')) {
      try {
        _decodedTreasurerSig = base64Decode(rawSig.split(',').last.trim());
      } catch (_) {}
    }
    final rawLogo = (_setting['logo_url']?.toString() ?? widget.schoolProfile?['logo']?.toString() ?? '').trim();
    if (rawLogo.startsWith('data:image') && rawLogo.contains(',')) {
      try {
        _decodedLogoBytes = base64Decode(rawLogo.split(',').last.trim());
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

  double _asDouble(dynamic val) {
    if (val is num) return val.toDouble();
    return double.tryParse('${val ?? 0}') ?? 0.0;
  }

  String _formatRp(dynamic val) {
    final n = _asDouble(val).round();
    final str = n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return 'Rp $str';
  }

  String _formatTanggalId(String? raw, {bool withTime = false}) {
    if (raw == null || raw.trim().isEmpty) return '-';
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return raw;
    final datePart = '${parsed.day} ${_bulanId[parsed.month]} ${parsed.year}';
    if (!withTime) return datePart;
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '$datePart, $hh.$mm';
  }

  String _terbilang(num angka) {
    const bilangan = [
      '',
      'Satu',
      'Dua',
      'Tiga',
      'Empat',
      'Lima',
      'Enam',
      'Tujuh',
      'Delapan',
      'Sembilan',
      'Sepuluh',
      'Sebelas',
    ];
    final n = angka.abs().floor();
    if (n == 0) return 'Nol Rupiah';

    String konversi(int numVal) {
      if (numVal < 12) return bilangan[numVal];
      if (numVal < 20) return '${konversi(numVal - 10)} Belas';
      if (numVal < 100) return '${konversi(numVal ~/ 10)} Puluh ${konversi(numVal % 10)}';
      if (numVal < 200) return 'Seratus ${konversi(numVal - 100)}';
      if (numVal < 1000) return '${konversi(numVal ~/ 100)} Ratus ${konversi(numVal % 100)}';
      if (numVal < 2000) return 'Seribu ${konversi(numVal - 1000)}';
      if (numVal < 1000000) return '${konversi(numVal ~/ 1000)} Ribu ${konversi(numVal % 1000)}';
      if (numVal < 1000000000) return '${konversi(numVal ~/ 1000000)} Juta ${konversi(numVal % 1000000)}';
      if (numVal < 1000000000000) return '${konversi(numVal ~/ 1000000000)} Miliar ${konversi(numVal % 1000000000)}';
      return '';
    }

    final words = konversi(n).replaceAll(RegExp(r'\s+'), ' ').trim();
    return '$words Rupiah';
  }

  String _buildPdfFileName() {
    final noTrx = (_trx['no_transaksi'] ?? widget.receiptData['no_transaksi'] ?? 'TRX').toString().trim();
    final studentName = (_trx['student_name'] ?? widget.receiptData['student_name'] ?? 'Siswa').toString().trim();
    final cleanNo = noTrx.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
    final cleanName = studentName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return 'Kwitansi_${cleanNo}_${cleanName.isNotEmpty ? cleanName : 'Siswa'}.pdf';
  }

  Future<Uint8List> _generateReceiptPdfBytes() async {
    await Future.delayed(const Duration(milliseconds: 50));
    final renderObj = _sheetBoundaryKey.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary) {
      throw Exception('Lembar kwitansi belum siap diproses. Silakan coba lagi.');
    }

    final ui.Image captured = await renderObj.toImage(pixelRatio: 2.5);
    final ByteData? byteData = await captured.toByteData(format: ui.ImageByteFormat.png);
    captured.dispose();
    if (byteData == null) {
      throw Exception('Gagal mengonversi lembar kwitansi ke gambar.');
    }

    final Uint8List pngBytes = byteData.buffer.asUint8List();
    final noTrx = (_trx['no_transaksi'] ?? widget.receiptData['no_transaksi'] ?? '').toString();
    final schoolName = (_setting['nama_sekolah'] ?? widget.schoolProfile?['school_name'] ?? 'SIM Keuangan Sekolah').toString();

    final doc = pw.Document(
      title: 'Kwitansi Pembayaran - $noTrx',
      author: schoolName,
    );
    final memImage = pw.MemoryImage(pngBytes);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(12 * PdfPageFormat.mm),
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
      final pdfBytes = await _generateReceiptPdfBytes();
      final fileName = _buildPdfFileName();
      final notice = await PdfDownloadHelper.saveOrSharePdf(
        bytes: pdfBytes,
        fileName: fileName,
        documentLabel: 'Kwitansi Pembayaran',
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
          child: Icon(icon, size: 17, color: onPressed == null ? const Color(0xFF94A3B8) : _emeraldDark),
        ),
      ),
    );
  }

  Widget _buildDigitalStamp(String noTrx) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _emeraldPrimary, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'LUNAS / TERVERIFIKASI',
            style: GoogleFonts.inter(
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.7,
              color: _emeraldDark,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            noTrx,
            style: GoogleFonts.robotoMono(fontSize: 8, fontWeight: FontWeight.w600, color: _emeraldDark),
          ),
        ],
      ),
    );
  }

  Widget _buildReceiptSheet() {
    final trx = _trx;
    final setting = _setting;
    final school = widget.schoolProfile ?? {};
    final items = _items;

    final noTrx = (trx['no_transaksi'] ?? widget.receiptData['no_transaksi'] ?? '-').toString();
    final studentName = (trx['student_name'] ?? widget.receiptData['student_name'] ?? '-').toString();
    final nis = (trx['nis'] ?? widget.receiptData['nis'] ?? '-').toString();
    final nisn = (trx['nisn'] ?? widget.receiptData['nisn'] ?? '').toString().trim();
    final className = (trx['class_name'] ?? widget.receiptData['class_name'] ?? '-').toString();
    final academicYear = (trx['academic_year_name'] ?? widget.receiptData['academic_year_name'] ?? '-').toString();
    final metodeBayar = (trx['metode_bayar'] ?? widget.receiptData['metode_bayar'] ?? 'Tunai').toString();
    final kasirNama = (trx['kasir_nama'] ?? widget.receiptData['kasir_nama'] ?? 'Bendahara Sekolah').toString();
    final totalBayar = _asDouble(trx['total_bayar'] ?? widget.receiptData['total_bayar']);
    final tanggalBayar = (trx['tanggal_bayar'] ?? widget.receiptData['tanggal_bayar'])?.toString();
    final tanggalVerif = (widget.receiptData['tanggal_verifikasi'] ?? trx['tanggal_bayar'])?.toString();

    final namaSekolah = (setting['nama_sekolah']?.toString().trim().isNotEmpty == true)
        ? setting['nama_sekolah'].toString().trim()
        : (school['school_name']?.toString().trim().isNotEmpty == true ? school['school_name'].toString().trim() : 'SMA Negeri 4 Singaraja');
    final alamatSekolah = (setting['alamat_sekolah']?.toString().trim().isNotEmpty == true)
        ? setting['alamat_sekolah'].toString().trim()
        : (school['address']?.toString().trim().isNotEmpty == true ? school['address'].toString().trim() : 'Jl. Pendidikan');
    final telepon = (setting['telepon']?.toString().trim().isNotEmpty == true)
        ? setting['telepon'].toString().trim()
        : (school['phone']?.toString().trim().isNotEmpty == true ? school['phone'].toString().trim() : '-');
    final npsn = (school['npsn']?.toString().trim() ?? '');

    final namaBendahara = (setting['nama_bendahara']?.toString().trim().isNotEmpty == true)
        ? setting['nama_bendahara'].toString().trim()
        : kasirNama;
    final nipBendahara = (setting['nip_bendahara']?.toString().trim() ?? '');
    final jabatanBendahara = (setting['jabatan_bendahara']?.toString().trim().isNotEmpty == true)
        ? setting['jabatan_bendahara'].toString().trim()
        : 'Bendahara Sekolah';
    final footerKwitansi = (setting['footer_kwitansi']?.toString().trim().isNotEmpty == true)
        ? setting['footer_kwitansi'].toString().trim()
        : 'Simpan kwitansi ini sebagai bukti pembayaran yang sah.';

    final kotaPengesahan = (school['regency']?.toString().trim().isNotEmpty == true)
        ? school['regency'].toString().trim()
        : 'Singaraja';

    final rawLogo = (school['logo']?.toString().trim().isNotEmpty == true)
        ? school['logo'].toString().trim()
        : (setting['logo_url']?.toString().trim() ?? '');
    final logoUrl = rawLogo.startsWith('data:image') ? '' : ApiEndpoints.resolveMediaUrl(rawLogo);

    final rawSig = (setting['ttd_bendahara']?.toString() ?? '').trim();
    final sigUrl = rawSig.startsWith('data:image') ? '' : ApiEndpoints.resolveMediaUrl(rawSig);
    final hasSigAsset = !_sigImageError && (_decodedTreasurerSig != null || sigUrl.isNotEmpty);

    final hasNonSpp = items.any((it) => (it['tipe']?.toString().toLowerCase() ?? '') == 'non_spp');
    final receiptSubtitle = hasNonSpp
        ? 'KWITANSI PEMBAYARAN ADMINISTRASI & IURAN SEKOLAH'
        : 'KWITANSI PEMBAYARAN SUMBANGAN PEMBINAAN PENDIDIKAN (SPP)';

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
          padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. KOP SEKOLAH RESMI
              Container(
                padding: const EdgeInsets.only(bottom: 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFF1F2937), width: 2.5)),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 62,
                      height: 62,
                      child: _decodedLogoBytes != null
                          ? Image.memory(_decodedLogoBytes!, fit: BoxFit.contain)
                          : (logoUrl.isNotEmpty
                              ? Image.network(
                                  logoUrl,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                )
                              : const SizedBox.shrink()),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            namaSekolah.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                              color: const Color(0xFF111827),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$alamatSekolah • Telp: $telepon${npsn.isNotEmpty ? ' • NPSN: $npsn' : ''}',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF4B5563)),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            receiptSubtitle,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                              color: _emeraldDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 62),
                  ],
                ),
              ),
              Container(height: 2, color: Colors.white),
              Container(height: 1, color: const Color(0xFF4B5563)),
              const SizedBox(height: 16),

              // 2. KOTAK IDENTITAS TRANSAKSI & SISWA (PERSIS WEB)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('No. Kwitansi:', style: GoogleFonts.inter(fontSize: 10.5, color: const Color(0xFF64748B))),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      noTrx,
                                      style: GoogleFonts.robotoMono(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF0F172A),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFD1FAE5),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: const Color(0xFF6EE7B7)),
                                    ),
                                    child: Text(
                                      'SAH / LUNAS',
                                      style: GoogleFonts.inter(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: _emeraldDark,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('Tanggal Bayar:', style: GoogleFonts.inter(fontSize: 10.5, color: const Color(0xFF64748B))),
                              const SizedBox(height: 2),
                              Text(
                                _formatTanggalId(tanggalBayar, withTime: true),
                                textAlign: TextAlign.right,
                                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF0F172A)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Nama Siswa:', style: GoogleFonts.inter(fontSize: 10.5, color: const Color(0xFF64748B))),
                              const SizedBox(height: 2),
                              Text(
                                '$studentName (NIS: $nis${nisn.isNotEmpty && nisn != '-' ? ' / NISN: $nisn' : ''})',
                                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF0F172A)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('Kelas / Tahun Ajaran:', style: GoogleFonts.inter(fontSize: 10.5, color: const Color(0xFF64748B))),
                              const SizedBox(height: 2),
                              Text(
                                '$className • T.A. $academicYear',
                                textAlign: TextAlign.right,
                                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF0F172A)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 3. TABEL RINCIAN PEMBAYARAN (PERSIS WEB)
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Table(
                      columnWidths: const {
                        0: FixedColumnWidth(46),
                        1: FlexColumnWidth(4.5),
                        2: FixedColumnWidth(124),
                        3: FixedColumnWidth(154),
                      },
                      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                      children: [
                        // Header Tabel
                        TableRow(
                          decoration: const BoxDecoration(
                            color: Color(0xFFF1F5F9),
                            border: Border(bottom: BorderSide(color: Color(0xFFCBD5E1))),
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                              child: Text('No', textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF334155))),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                              child: Text('Uraian Pembayaran', style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF334155))),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                              child: Text('Potongan', textAlign: TextAlign.right, style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF334155))),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                              child: Text('Jumlah (Rp)', textAlign: TextAlign.right, style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF334155))),
                            ),
                          ],
                        ),
                        // Item Rows
                        ...List.generate(items.length, (idx) {
                          final it = items[idx];
                          final itemLabel = (it['pos_name']?.toString().trim().isNotEmpty == true)
                              ? it['pos_name'].toString().trim()
                              : (it['item_name']?.toString().trim().isNotEmpty == true
                                  ? it['item_name'].toString().trim()
                                  : (it['nama_bulan'] != null
                                      ? 'SPP Bulan ${it['nama_bulan']} ${it['tahun_kalender'] ?? ''}'.trim()
                                      : 'Pembayaran SPP'));
                          final potongan = _asDouble(it['potongan']);
                          final ketPot = (it['keterangan_potongan']?.toString().trim() ?? '');
                          final nominal = _asDouble(it['nominal_akhir'] ?? it['nominal'] ?? it['amount']);

                          return TableRow(
                            decoration: const BoxDecoration(
                              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                            ),
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                child: Text(
                                  '${idx + 1}',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF94A3B8)),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      itemLabel,
                                      style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF0F172A)),
                                    ),
                                    if (potongan > 0)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          ketPot.isNotEmpty ? ketPot : 'Potongan Khusus',
                                          style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: const Color(0xFF7E22CE)),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                child: Text(
                                  potongan > 0 ? _formatRp(potongan) : '-',
                                  textAlign: TextAlign.right,
                                  style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF64748B)),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                child: Text(
                                  _formatRp(nominal),
                                  textAlign: TextAlign.right,
                                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF0F172A)),
                                ),
                              ),
                            ],
                          );
                        }),
                      ],
                    ),
                    // Total Row (colSpan 3 + kolom Jumlah 154px persis Web)
                    Container(
                      color: const Color(0xFFF8FAFC),
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                              child: Text(
                                'TOTAL DIBAYAR ($metodeBayar):',
                                textAlign: TextAlign.right,
                                style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w900, color: const Color(0xFF1E293B)),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 154,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                              child: Text(
                                _formatRp(totalBayar),
                                textAlign: TextAlign.right,
                                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w900, color: _emeraldDark),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 4. KOTAK TERBILANG (PERSIS WEB PDF)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  'Terbilang: # ${_terbilang(totalBayar)} #',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    fontStyle: FontStyle.italic,
                    color: const Color(0xFF1E293B),
                  ),
                ),
              ),
              const SizedBox(height: 26),

              // 5. BLOK TANDA TANGAN & PENGESAHAN (2 KOLOM PERSIS WEB)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // KIRI: PENYETOR / SISWA
                  Expanded(
                    child: Column(
                      children: [
                        const SizedBox(height: 18),
                        Text('Penyetor / Siswa,', style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF4B5563))),
                        const SizedBox(height: 68),
                        Text(
                          studentName,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.underline,
                            color: const Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'NIS: $nis',
                          style: GoogleFonts.robotoMono(fontSize: 10, color: const Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  // KANAN: BENDAHARA SEKOLAH + TTD DIGITAL
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          '$kotaPengesahan, ${_formatTanggalId(tanggalVerif)}',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF4B5563)),
                        ),
                        Text(
                          '$jabatanBendahara,',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF374151)),
                        ),
                        SizedBox(
                          height: 68,
                          child: Center(
                            child: hasSigAsset
                                ? (_decodedTreasurerSig != null
                                    ? Image.memory(
                                        _decodedTreasurerSig!,
                                        height: 62,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => _buildDigitalStamp(noTrx),
                                      )
                                    : Image.network(
                                        sigUrl,
                                        height: 62,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) {
                                          WidgetsBinding.instance.addPostFrameCallback((_) {
                                            if (mounted && !_sigImageError) setState(() => _sigImageError = true);
                                          });
                                          return _buildDigitalStamp(noTrx);
                                        },
                                      ))
                                : _buildDigitalStamp(noTrx),
                          ),
                        ),
                        Text(
                          namaBendahara,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.underline,
                            color: const Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'NIP: ${nipBendahara.isNotEmpty ? nipBendahara : '-'}',
                          style: GoogleFonts.robotoMono(fontSize: 10, color: const Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // 6. FOOTER DOKUMEN
              Container(
                padding: const EdgeInsets.only(top: 10),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                ),
                child: Column(
                  children: [
                    Text(
                      footerKwitansi,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(fontSize: 10.5, color: const Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Kwitansi elektronik sah diterbitkan oleh SIM Keuangan $namaSekolah • #$noTrx',
                      textAlign: TextAlign.center,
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
    final trx = _trx;
    final noTrx = (trx['no_transaksi'] ?? widget.receiptData['no_transaksi'] ?? '-').toString();
    final studentName = (trx['student_name'] ?? widget.receiptData['student_name'] ?? '-').toString();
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
                gradient: LinearGradient(colors: [_emeraldDark, _emeraldPrimary]),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.receipt_long_rounded, color: Color(0xFFA7F3D0), size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pratinjau Kwitansi Pembayaran',
                          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.8),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '$noTrx • $studentName',
                          style: GoogleFonts.plusJakartaSans(color: const Color(0xFFD1FAE5), fontSize: 11),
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
                color: Color(0xFFECFDF5),
                border: Border(bottom: BorderSide(color: Color(0xFFA7F3D0))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pinch_outlined, size: 15, color: _emeraldDark),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Kwitansi Resmi • Cubit layar atau pakai tombol zoom',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: _emeraldDark, fontWeight: FontWeight.w600),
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
                        color: isZoomed ? const Color(0xFFD1FAE5) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: isZoomed ? _emeraldPrimary : const Color(0xFFCBD5E1)),
                      ),
                      child: Text(
                        isZoomed ? '${(_currentScale * 100).round()}%' : 'Pas',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.bold, color: _emeraldDark),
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

            // Area Pratinjau Lembar Kwitansi (Auto-Fit + Pinch-to-Zoom)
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
                                child: _buildReceiptSheet(),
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

            // Footer Modal: Tombol Download Kwitansi (PDF)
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
                    backgroundColor: _emeraldPrimary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _emeraldPrimary.withValues(alpha: 0.55),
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
                    _isExporting ? 'Memproses PDF...' : 'Download Kwitansi (PDF)',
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
