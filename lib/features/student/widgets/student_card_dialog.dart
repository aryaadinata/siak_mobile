import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:barcode/barcode.dart' as bc;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/pdf_download_helper.dart';

/// Modal Pratinjau & Unduh Kartu Pelajar Elektronik (E-Card)
/// 100% sinkron dengan StudentCardModal.tsx & StudentCardRenderer.tsx versi Web
class StudentCardDialog extends StatefulWidget {
  final Map<String, dynamic> student;
  final Map<String, dynamic>? classInfo;
  final bool inlinePreview;
  final VoidCallback? onTap;

  const StudentCardDialog({
    super.key,
    required this.student,
    this.classInfo,
    this.inlinePreview = false,
    this.onTap,
  });

  @override
  State<StudentCardDialog> createState() => _StudentCardDialogState();
}

class _StudentCardDialogState extends State<StudentCardDialog> {
  final GlobalKey _frontBoundaryKey = GlobalKey();
  final GlobalKey _backBoundaryKey = GlobalKey();

  bool _isLoading = true;
  bool _isDownloading = false;
  String? _statusNotice;
  bool _statusIsError = false;
  Timer? _noticeTimer;

  Map<String, dynamic> _school = {};
  Map<String, dynamic>? _template;
  String _orientationMode = 'landscape'; // 'landscape' | 'portrait' | 'both'
  String _orientation = 'landscape'; // 'landscape' | 'portrait'
  String _activeSide = 'both'; // 'both' | 'front' | 'back'

  @override
  void initState() {
    super.initState();
    _loadCardConfig();
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    super.dispose();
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

  Future<void> _loadCardConfig({String? requestedOrientation}) async {
    if (mounted) setState(() => _isLoading = true);
    try {
      String targetOri = requestedOrientation ?? _orientation;

      // 1. Ambil profil sekolah jika belum ada
      if (_school.isEmpty) {
        try {
          final schoolRes = await ApiService.get(ApiEndpoints.schoolProfile);
          if (schoolRes.statusCode == 200) {
            final sJson = jsonDecode(utf8.decode(schoolRes.bodyBytes));
            if (sJson is Map<String, dynamic>) {
              _school = sJson;
              final mode = (sJson['card_orientation_mode']?.toString() ?? 'both').trim().toLowerCase();
              if (mode == 'portrait' || mode == 'landscape' || mode == 'both') {
                _orientationMode = mode;
                if (requestedOrientation == null && (mode == 'portrait' || mode == 'landscape')) {
                  targetOri = mode;
                }
              }
            }
          }
        } catch (_) {}
      }

      // 2. Ambil template kartu pelajar sesuai orientasi
      try {
        final tmplRes = await ApiService.get(ApiEndpoints.studentCardTemplate(targetOri));
        if (tmplRes.statusCode == 200) {
          final tJson = jsonDecode(utf8.decode(tmplRes.bodyBytes));
          if (tJson is Map<String, dynamic>) {
            final rawTmpl = tJson['template'] is Map<String, dynamic>
                ? tJson['template'] as Map<String, dynamic>
                : (tJson['layout_config'] != null ? tJson : null);
            final modeFromTmpl = (tJson['card_orientation_mode']?.toString() ?? '').trim().toLowerCase();
            if (modeFromTmpl == 'portrait' || modeFromTmpl == 'landscape' || modeFromTmpl == 'both') {
              _orientationMode = modeFromTmpl;
              if (modeFromTmpl == 'portrait' || modeFromTmpl == 'landscape') {
                targetOri = modeFromTmpl;
              }
            }
            if (mounted) {
              setState(() {
                _orientation = targetOri;
                _template = rawTmpl;
              });
            }
          }
        }
      } catch (_) {
        if (mounted) setState(() => _orientation = targetOri);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _switchOrientation(String ori) async {
    if (ori == _orientation || _isLoading) return;
    setState(() => _orientation = ori);
    await _loadCardConfig(requestedOrientation: ori);
  }

  // ---- Helpers ----

  Color _parseHexColor(dynamic raw, Color fallback) {
    final s = (raw?.toString() ?? '').trim();
    if (s.isEmpty) return fallback;
    final clean = s.replaceFirst('#', '');
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    } else if (clean.length == 8) {
      final v = int.tryParse(clean, radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  double _toDouble(dynamic val, double fallback) {
    if (val == null) return fallback;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? fallback;
  }

  FontWeight _parseFontWeight(dynamic raw, FontWeight fallback) {
    final s = (raw?.toString() ?? '').trim().toLowerCase();
    switch (s) {
      case '900':
      case 'black':
        return FontWeight.w900;
      case '800':
      case 'extrabold':
        return FontWeight.w800;
      case '700':
      case 'bold':
        return FontWeight.w700;
      case '600':
      case 'semibold':
        return FontWeight.w600;
      case '500':
      case 'medium':
        return FontWeight.w500;
      case '400':
      case 'normal':
        return FontWeight.w400;
      default:
        return fallback;
    }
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

  String _formatTodayIndo() {
    final now = DateTime.now();
    return _formatDateIndo(
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
    );
  }

  String _formatBirthInfo() {
    final place = (widget.student['birth_place']?.toString() ?? '').trim();
    final bday = _formatDateIndo(widget.student['birthday']?.toString());
    if (place.isNotEmpty && place != '-' && bday != '-') {
      return '$place, $bday';
    }
    if (place.isNotEmpty && place != '-') return place;
    return bday;
  }

  String _formatGenderIndo(dynamic sex) {
    final s = (sex?.toString() ?? '').trim().toLowerCase();
    if (s == 'male' || s == 'm' || s == 'l' || s == 'laki-laki' || s == 'laki - laki') {
      return 'Laki-laki';
    }
    if (s == 'female' || s == 'f' || s == 'p' || s == 'perempuan' || s == 'wanita') {
      return 'Perempuan';
    }
    final raw = (sex?.toString() ?? '').trim();
    return raw.isNotEmpty ? raw : '-';
  }

  String _barcodeValue() {
    final nisn = (widget.student['nisn']?.toString() ?? '').trim();
    if (nisn.isNotEmpty && nisn != '-') return nisn;
    final nis = (widget.student['nis']?.toString() ?? '').trim();
    if (nis.isNotEmpty && nis != '-') return nis;
    return '${widget.student['id'] ?? '0'}'.padLeft(8, '0');
  }

  String _verifyUrl() {
    final uid = (widget.student['student_unique_id']?.toString() ??
            widget.student['student_id']?.toString() ??
            widget.student['id']?.toString() ??
            '')
        .trim();
    final apiUri = Uri.tryParse(ApiEndpoints.baseUrl);
    if (apiUri != null && apiUri.host.isNotEmpty) {
      return '${apiUri.scheme}://${apiUri.host}:3000/verify/student/$uid';
    }
    return '/verify/student/$uid';
  }

  String _buildPdfFileName() {
    final nisn = (widget.student['nisn']?.toString() ?? '').trim();
    final nis = (widget.student['nis']?.toString() ?? '').trim();
    final idPart = (nisn.isNotEmpty && nisn != '-')
        ? nisn
        : ((nis.isNotEmpty && nis != '-') ? nis : '${widget.student['id'] ?? 'siswa'}');
    final rawName = (widget.student['name']?.toString() ?? 'siswa').trim().toLowerCase();
    final cleanName = rawName.replaceAll(RegExp(r'[^a-z0-9_-]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return 'Kartu_Pelajar_${_orientation}_${idPart}_${cleanName.isNotEmpty ? cleanName : 'siswa'}.pdf';
  }

  // ---- Export PDF Standar CR-80 (85.6mm x 53.98mm) ----

  Future<Uint8List?> _captureBoundaryPng(GlobalKey key) async {
    final renderObj = key.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary) return null;
    final ui.Image captured = await renderObj.toImage(pixelRatio: 3.0);
    final ByteData? byteData = await captured.toByteData(format: ui.ImageByteFormat.png);
    captured.dispose();
    return byteData?.buffer.asUint8List();
  }

  Future<void> _handleDownloadPdf() async {
    if (_isDownloading || _isLoading) return;
    setState(() {
      _isDownloading = true;
      _statusNotice = null;
    });
    try {
      await Future.delayed(const Duration(milliseconds: 60));

      final pages = <Uint8List>[];
      if (_activeSide == 'both' || _activeSide == 'front') {
        final frontPng = await _captureBoundaryPng(_frontBoundaryKey);
        if (frontPng != null) pages.add(frontPng);
      }
      if (_activeSide == 'both' || _activeSide == 'back') {
        final backPng = await _captureBoundaryPng(_backBoundaryKey);
        if (backPng != null) pages.add(backPng);
      }

      if (pages.isEmpty) {
        throw Exception('Elemen kartu pelajar belum siap. Silakan coba sesaat lagi.');
      }

      // Ukuran CR-80 internasional (persis StudentCardModal.tsx Web: 85.6mm x 53.98mm)
      final isPortrait = _orientation == 'portrait';
      final pageFormat = PdfPageFormat(
        (isPortrait ? 53.98 : 85.6) * PdfPageFormat.mm,
        (isPortrait ? 85.6 : 53.98) * PdfPageFormat.mm,
        marginAll: 0,
      );

      final doc = pw.Document(
        title: 'Kartu Pelajar - ${widget.student['name'] ?? ''}',
        author: _school['school_name']?.toString() ?? 'Sekolah',
      );

      for (final pngBytes in pages) {
        final memImg = pw.MemoryImage(pngBytes);
        doc.addPage(
          pw.Page(
            pageFormat: pageFormat,
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.SizedBox(
              width: pageFormat.width,
              height: pageFormat.height,
              child: pw.Image(memImg, fit: pw.BoxFit.fill),
            ),
          ),
        );
      }

      final pdfBytes = await doc.save();
      final fileName = _buildPdfFileName();
      final notice = await PdfDownloadHelper.saveOrSharePdf(
        bytes: pdfBytes,
        fileName: fileName,
        documentLabel: 'Kartu Pelajar',
      );
      _showModalNotice(notice);
    } catch (e) {
      _showModalNotice(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  // ---- Renderers (1:1 StudentCardRenderer.tsx) ----

  Widget _buildCustomSignature(Map<String, dynamic> sigCfg) {
    if (sigCfg['visible'] != true) return const SizedBox.shrink();

    final showDate = sigCfg['showDate'] != false;
    final showTitle = sigCfg['showTitle'] != false;
    final showSignatureImg = sigCfg['showSignatureImg'] != false;
    final showName = sigCfg['showName'] != false;
    final showNip = sigCfg['showNip'] != false;

    final city = (_school['regency']?.toString().trim().isNotEmpty == true)
        ? _school['regency'].toString().trim()
        : ((_school['district']?.toString().trim().isNotEmpty == true)
            ? _school['district'].toString().trim()
            : 'Buleleng');
    final actualTitle = (sigCfg['titleLabel']?.toString().trim().isNotEmpty == true)
        ? sigCfg['titleLabel'].toString().trim()
        : 'Kepala Sekolah,';
    final customName = (sigCfg['customName']?.toString() ?? '').trim();
    final actualName = customName.isNotEmpty
        ? customName
        : (_school['headmaster_name']?.toString().trim().isNotEmpty == true
            ? _school['headmaster_name'].toString().trim()
            : 'Kepala Sekolah');
    final customNip = (sigCfg['customNip']?.toString() ?? '').trim();
    final actualNip = customNip.isNotEmpty
        ? customNip
        : (_school['headmaster_nip']?.toString().trim().isNotEmpty == true
            ? _school['headmaster_nip'].toString().trim()
            : '-');

    final sigUrl = ApiEndpoints.resolveMediaUrl(_school['headmaster_signature']?.toString());
    final alignStr = (sigCfg['textAlign']?.toString() ?? 'center').toLowerCase();
    final crossAlign = alignStr == 'left'
        ? CrossAxisAlignment.start
        : alignStr == 'right'
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.center;
    final dxFraction = alignStr == 'center' ? -0.5 : (alignStr == 'right' ? -1.0 : 0.0);

    final x = _toDouble(sigCfg['x'], 460);
    final y = _toDouble(sigCfg['y'], 240);
    final signWidth = _toDouble(sigCfg['signWidth'], 130);
    final signHeight = _toDouble(sigCfg['signHeight'], 52);
    final signOffsetX = _toDouble(sigCfg['signOffsetX'], 0);
    final signOffsetY = _toDouble(sigCfg['signOffsetY'], 12);
    final signSpacing = _toDouble(sigCfg['signSpacing'], 32);

    return Positioned(
      left: x,
      top: y,
      child: FractionalTranslation(
        translation: Offset(dxFraction, 0),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: alignStr == 'left'
              ? Alignment.topLeft
              : alignStr == 'right'
                  ? Alignment.topRight
                  : Alignment.topCenter,
          children: [
            // Layer 0 (belakang teks): Scan TTD & Cap Kepala Sekolah
            if (showSignatureImg && sigUrl.isNotEmpty)
              Positioned(
                top: signOffsetY,
                child: Transform.translate(
                  offset: Offset(signOffsetX, 0),
                  child: SizedBox(
                    width: signWidth,
                    height: signHeight,
                    child: Image.network(
                      sigUrl,
                      fit: BoxFit.contain,
                      alignment: alignStr == 'left'
                          ? Alignment.centerLeft
                          : alignStr == 'right'
                              ? Alignment.centerRight
                              : Alignment.center,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),

            // Layer 1 (depan): Tanggal, Jabatan, Spacer, Nama & NIP (1:1 StudentCardRenderer.tsx)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: crossAlign,
              children: [
                if (showDate)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '$city, ${_formatTodayIndo()}',
                      softWrap: false,
                      style: GoogleFonts.inter(
                        fontSize: _toDouble(sigCfg['dateFontSize'], 9),
                        fontWeight: FontWeight.w600,
                        color: _parseHexColor(sigCfg['dateColor'], const Color(0xFF475569)),
                        height: 1.25,
                      ),
                    ),
                  ),
                if (showTitle)
                  Text(
                    actualTitle,
                    softWrap: false,
                    style: GoogleFonts.inter(
                      fontSize: _toDouble(sigCfg['titleFontSize'], 9.5),
                      fontWeight: FontWeight.w700,
                      color: _parseHexColor(sigCfg['titleColor'], const Color(0xFF1E293B)),
                      height: 1.25,
                    ),
                  ),
                SizedBox(height: signSpacing),
                if (showName)
                  Text(
                    actualName,
                    softWrap: false,
                    style: GoogleFonts.inter(
                      fontSize: _toDouble(sigCfg['nameFontSize'], 10),
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.2,
                      color: _parseHexColor(sigCfg['nameColor'], const Color(0xFF020617)),
                      decoration: sigCfg['nameUnderline'] != false ? TextDecoration.underline : TextDecoration.none,
                      height: 1.2,
                    ),
                  ),
                if (showNip)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'NIP. $actualNip',
                      softWrap: false,
                      style: GoogleFonts.robotoMono(
                        fontSize: _toDouble(sigCfg['nipFontSize'], 8.5),
                        fontWeight: FontWeight.w600,
                        color: _parseHexColor(sigCfg['nipColor'], const Color(0xFF475569)),
                        height: 1.2,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomCardFace(String side, Map<String, dynamic> template) {
    final config = (template['layout_config'] is Map<String, dynamic>)
        ? template['layout_config'] as Map<String, dynamic>
        : <String, dynamic>{};
    final canvas = (config['canvas'] is Map<String, dynamic>)
        ? config['canvas'] as Map<String, dynamic>
        : <String, dynamic>{};
    final elements = (config['elements'] is Map<String, dynamic>)
        ? config['elements'] as Map<String, dynamic>
        : <String, dynamic>{};

    final double canvasW = _toDouble(canvas['width'], _orientation == 'portrait' ? 366 : 580);
    final double canvasH = _toDouble(canvas['height'], _orientation == 'portrait' ? 580 : 366);

    final rawBg = side == 'front' ? template['bg_front']?.toString() : template['bg_back']?.toString();
    final bgUrl = ApiEndpoints.resolveMediaUrl(rawBg);
    final logoUrl = ApiEndpoints.resolveMediaUrl(_school['logo']?.toString());
    final photoUrl = ApiEndpoints.resolveMediaUrl(widget.student['photo']?.toString());

    final sigCfg = (elements['signature'] is Map<String, dynamic>)
        ? elements['signature'] as Map<String, dynamic>
        : <String, dynamic>{};
    final sigTargetSide = (sigCfg['targetSide']?.toString() ?? 'front').toLowerCase();

    final watermarkCfg = (elements['watermark'] is Map<String, dynamic>)
        ? elements['watermark'] as Map<String, dynamic>
        : <String, dynamic>{};
    final headerCfg = (elements['header'] is Map<String, dynamic>)
        ? elements['header'] as Map<String, dynamic>
        : <String, dynamic>{};
    final photoCfg = (elements['photo'] is Map<String, dynamic>)
        ? elements['photo'] as Map<String, dynamic>
        : <String, dynamic>{};
    final nameCfg = (elements['name'] is Map<String, dynamic>)
        ? elements['name'] as Map<String, dynamic>
        : <String, dynamic>{};
    final bioCfg = (elements['biodata'] is Map<String, dynamic>)
        ? elements['biodata'] as Map<String, dynamic>
        : <String, dynamic>{};
    final qrCfg = (elements['qr_code'] is Map<String, dynamic>)
        ? elements['qr_code'] as Map<String, dynamic>
        : <String, dynamic>{};
    final bcCfg = (elements['barcode'] is Map<String, dynamic>)
        ? elements['barcode'] as Map<String, dynamic>
        : <String, dynamic>{};
    final rulesCfg = (elements['rules'] is Map<String, dynamic>)
        ? elements['rules'] as Map<String, dynamic>
        : <String, dynamic>{};
    final contactCfg = (elements['back_contact'] is Map<String, dynamic>)
        ? elements['back_contact'] as Map<String, dynamic>
        : <String, dynamic>{};

    final schoolName = _school['school_name']?.toString() ?? 'SMA Negeri 4 Singaraja';

    return SizedBox(
      width: canvasW,
      height: canvasH,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // 1. Background Blanko Kustom atau Gradasi Default
          Positioned.fill(
            child: bgUrl.isNotEmpty
                ? Image.network(
                    bgUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(color: Colors.white),
                  )
                : Container(
                    decoration: BoxDecoration(
                      gradient: side == 'front'
                          ? const LinearGradient(
                              colors: [Color(0xFFF8FAFC), Colors.white, Color(0xFFEFF6FF)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : null,
                      color: side == 'back' ? Colors.white : null,
                    ),
                  ),
          ),

          // 2. Watermark (jika aktif & tanpa blanko)
          if (side == 'front' && watermarkCfg['visible'] == true && bgUrl.isEmpty && logoUrl.isNotEmpty)
            Positioned.fill(
              child: Center(
                child: Opacity(
                  opacity: _toDouble(watermarkCfg['opacity'], 0.05).clamp(0.0, 1.0),
                  child: Image.network(
                    logoUrl,
                    width: 240,
                    height: 240,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),

          // ===== SISI DEPAN KUSTOM =====
          if (side == 'front') ...[
            // Kop Header (jika visible)
            if (headerCfg['visible'] == true)
              Positioned(
                left: _toDouble(headerCfg['x'], 0),
                top: _toDouble(headerCfg['y'], 0),
                width: _toDouble(headerCfg['width'], canvasW),
                height: _toDouble(headerCfg['height'], 76),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF0D2A4A), Color(0xFF123963), Color(0xFF1D4ED8)],
                    ),
                    border: Border(bottom: BorderSide(color: Color(0xFFFBBF24), width: 2)),
                  ),
                  child: Row(
                    children: [
                      if (headerCfg['showLogo'] != false && logoUrl.isNotEmpty) ...[
                        Container(
                          width: 44,
                          height: 44,
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: Image.network(logoUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (headerCfg['showSchoolName'] != false)
                              Text(
                                schoolName.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            if (headerCfg['showNpsn'] != false)
                              Text(
                                'NPSN: ${_school['npsn'] ?? '-'}',
                                style: GoogleFonts.plusJakartaSans(color: const Color(0xFFDBEAFE), fontSize: 10, fontWeight: FontWeight.w600),
                              ),
                            if (headerCfg['showAddress'] != false)
                              Text(
                                _school['address']?.toString() ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(color: const Color(0xFFBFDBFE), fontSize: 9),
                              ),
                          ],
                        ),
                      ),
                      if (headerCfg['showCardBadge'] != false)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: const Color(0xFFFBBF24), borderRadius: BorderRadius.circular(8)),
                          child: Text(
                            (headerCfg['cardBadgeText']?.toString() ?? 'KARTU PELAJAR').toUpperCase(),
                            style: GoogleFonts.plusJakartaSans(
                              color: const Color(0xFF0D2A4A),
                              fontWeight: FontWeight.w900,
                              fontSize: 10,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

            // Foto Siswa (Rasio 3:4 center-crop persis cropImageTo3x4 Web)
            if (photoCfg['visible'] != false)
              Builder(
                builder: (_) {
                  final double bRadius = _toDouble(photoCfg['borderRadius'], 8);
                  final double bWidth = _toDouble(photoCfg['borderWidth'], 2);
                  final double innerR = (bRadius - bWidth).clamp(0.0, bRadius);
                  return Positioned(
                    left: _toDouble(photoCfg['x'], 24),
                    top: _toDouble(photoCfg['y'], 105),
                    width: _toDouble(photoCfg['width'], 118),
                    height: _toDouble(photoCfg['height'], 148),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(bRadius),
                        border: Border.all(
                          color: _parseHexColor(photoCfg['borderColor'], const Color(0xFFCBD5E1)),
                          width: bWidth,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(innerR),
                        child: photoUrl.isNotEmpty
                            ? Image.network(
                                photoUrl,
                                fit: BoxFit.cover,
                                alignment: Alignment.center,
                                errorBuilder: (_, __, ___) => const Icon(Icons.person_rounded, size: 46, color: AppColors.textMuted),
                              )
                            : const Icon(Icons.person_rounded, size: 46, color: AppColors.textMuted),
                      ),
                    ),
                  );
                },
              ),

            // Nama Siswa (Font Inter persis NextSiak Web)
            if (nameCfg['visible'] != false)
              Builder(
                builder: (_) {
                  final rawName = widget.student['name']?.toString() ?? '-';
                  final transform = (nameCfg['textTransform']?.toString() ?? 'uppercase').toLowerCase();
                  final displayName = transform == 'uppercase'
                      ? rawName.toUpperCase()
                      : transform == 'lowercase'
                          ? rawName.toLowerCase()
                          : rawName;
                  final alignStr = (nameCfg['textAlign']?.toString() ?? 'left').toLowerCase();
                  final dx = alignStr == 'center' ? -0.5 : (alignStr == 'right' ? -1.0 : 0.0);
                  final double nameX = _toDouble(nameCfg['x'], 150);
                  final double nameY = _toDouble(nameCfg['y'], 117);
                  final double maxNameW = alignStr == 'center'
                      ? (canvasW - 24)
                      : (canvasW - nameX - 12).clamp(120.0, canvasW);

                  final nameWidget = ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxNameW),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: alignStr == 'center'
                          ? Alignment.center
                          : (alignStr == 'right' ? Alignment.centerRight : Alignment.centerLeft),
                      child: Text(
                        displayName,
                        softWrap: false,
                        style: GoogleFonts.inter(
                          fontSize: _toDouble(nameCfg['fontSize'], 19),
                          fontWeight: _parseFontWeight(nameCfg['fontWeight'], FontWeight.w900),
                          letterSpacing: -0.2,
                          color: _parseHexColor(nameCfg['color'], const Color(0xFF0F172A)),
                          height: 1.25,
                        ),
                      ),
                    ),
                  );

                  return Positioned(
                    left: nameX,
                    top: nameY,
                    child: FractionalTranslation(
                      translation: Offset(dx, 0),
                      child: nameWidget,
                    ),
                  );
                },
              ),

            // Tabel Biodata Siswa (1:1 Tailwind grid-cols-[auto_12px_1fr] gap-x-1.5 leading-tight Web)
            if (bioCfg['visible'] != false)
              Builder(
                builder: (_) {
                  final fields = (bioCfg['fields'] is Map<String, dynamic>)
                      ? bioCfg['fields'] as Map<String, dynamic>
                      : <String, dynamic>{};
                  final double bioX = _toDouble(bioCfg['x'], 150);
                  final double bioY = _toDouble(bioCfg['y'], 150);
                  final double fSize = _toDouble(bioCfg['fontSize'], 15);
                  final double labelW = _toDouble(bioCfg['labelWidth'], 118);
                  final Color labelColor = _parseHexColor(bioCfg['labelColor'], const Color(0xFF475569));
                  final Color valueColor = _parseHexColor(bioCfg['valueColor'], const Color(0xFF0F172A));

                  // Pada Web (StudentCardRenderer.tsx:440), class `leading-tight` menetapkan line-height = 1.25
                  // sehingga baris biodata rapat & rapi (18.75px/baris) dan TIDAK bertabrakan dengan QR Code.
                  final bool qrVisible = qrCfg['visible'] != false;
                  final double qrX = _toDouble(qrCfg['x'], 451);
                  final double qrY = _toDouble(qrCfg['y'], 219);
                  final double qrSize = _toDouble(qrCfg['size'], 116);
                  final double rowHeightEst = fSize * 1.25;
                  final double valueStartX = bioX + labelW + 24;

                  final tableRows = <TableRow>[];
                  int rowIdx = 0;

                  void addRow(String label, String val, {bool mono = false, bool boldVal = false}) {
                    final double rowTop = bioY + (rowIdx * rowHeightEst);
                    final double rowBottom = rowTop + rowHeightEst;
                    final bool overlapsQrVertically = qrVisible && (rowBottom > qrY - 2) && (rowTop < qrY + qrSize);
                    final double maxValW = overlapsQrVertically && qrX > valueStartX + 40
                        ? (qrX - valueStartX - 10).clamp(70.0, canvasW - valueStartX - 10)
                        : (canvasW - valueStartX - 10).clamp(110.0, canvasW);

                    tableRows.add(
                      TableRow(
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(minWidth: labelW),
                            child: Text(
                              label,
                              softWrap: false,
                              style: GoogleFonts.inter(
                                fontSize: fSize,
                                fontWeight: FontWeight.w700,
                                color: labelColor,
                                height: 1.25,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 24,
                            child: Text(
                              ':',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                fontSize: fSize,
                                fontWeight: FontWeight.w700,
                                color: labelColor,
                                height: 1.25,
                              ),
                            ),
                          ),
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: maxValW),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                val.isNotEmpty ? val : '-',
                                softWrap: false,
                                style: mono
                                    ? GoogleFonts.robotoMono(
                                        fontSize: fSize,
                                        fontWeight: FontWeight.w700,
                                        color: valueColor,
                                        height: 1.25,
                                      )
                                    : GoogleFonts.inter(
                                        fontSize: fSize,
                                        fontWeight: boldVal ? FontWeight.w700 : FontWeight.w600,
                                        color: valueColor,
                                        height: 1.25,
                                      ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                    rowIdx++;
                  }

                  if (fields['nisn'] != false) addRow('NISN', widget.student['nisn']?.toString() ?? '-', mono: true, boldVal: true);
                  if (fields['nis'] != false) addRow('NIS', widget.student['nis']?.toString() ?? '-', mono: true, boldVal: true);
                  if (fields['birth_info'] != false) addRow('Tempat, Tgl Lahir', _formatBirthInfo());
                  if (fields['gender'] != false) addRow('Jenis Kelamin', _formatGenderIndo(widget.student['gender'] ?? widget.student['sex']));
                  final blood = (widget.student['blood_type']?.toString() ?? '').trim();
                  if (fields['blood_type'] != false && blood.isNotEmpty) addRow('Gol. Darah', blood, boldVal: true);

                  return Positioned(
                    left: bioX,
                    top: bioY,
                    child: Table(
                      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                      columnWidths: const {
                        0: IntrinsicColumnWidth(),
                        1: FixedColumnWidth(24),
                        2: IntrinsicColumnWidth(),
                      },
                      children: tableRows,
                    ),
                  );
                },
              ),

            // QR Code Verifikasi (p-1.5 rounded-xl border-slate-300 persis Web)
            if (qrCfg['visible'] != false)
              Positioned(
                left: _toDouble(qrCfg['x'], 451),
                top: _toDouble(qrCfg['y'], 219),
                width: _toDouble(qrCfg['size'], 116),
                height: _toDouble(qrCfg['size'], 116),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: _parseHexColor(qrCfg['bgColor'], Colors.white),
                    borderRadius: BorderRadius.circular(12),
                    border: qrCfg['showBorder'] != false ? Border.all(color: const Color(0xFFCBD5E1)) : null,
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4, offset: const Offset(0, 1)),
                    ],
                  ),
                  child: QrImageView(
                    data: _verifyUrl(),
                    version: QrVersions.auto,
                    errorCorrectionLevel: QrErrorCorrectLevel.H,
                    gapless: true,
                    padding: const EdgeInsets.all(1),
                    backgroundColor: _parseHexColor(qrCfg['bgColor'], Colors.white),
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF0F172A)),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF0F172A)),
                  ),
                ),
              ),

            // Barcode 1D (CODE128)
            if (bcCfg['visible'] != false)
              Positioned(
                left: _toDouble(bcCfg['x'], 29),
                top: _toDouble(bcCfg['y'], 268),
                width: _toDouble(bcCfg['width'], 118),
                height: _toDouble(bcCfg['height'], 36),
                child: _Code128BarcodeWidget(
                  data: _barcodeValue(),
                  width: _toDouble(bcCfg['width'], 118),
                  height: _toDouble(bcCfg['height'], 36),
                ),
              ),

            // TTD Kepsek di Depan (jika targetSide == 'front')
            if (sigTargetSide == 'front') _buildCustomSignature(sigCfg),
          ],

          // ===== SISI BELAKANG KUSTOM =====
          if (side == 'back') ...[
            if (rulesCfg['visible'] == true || contactCfg['visible'] == true)
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (rulesCfg['visible'] == true)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(colors: [Color(0xFF0D2A4A), Color(0xFF123963), Color(0xFF1D4ED8)]),
                                borderRadius: BorderRadius.circular(8),
                                border: const Border(bottom: BorderSide(color: Color(0xFFFBBF24), width: 2)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.shield_rounded, color: Color(0xFFFBBF24), size: 13),
                                  const SizedBox(width: 8),
                                  Text(
                                    (rulesCfg['headerText']?.toString() ?? 'KETENTUAN & TATA TERTIB').toUpperCase(),
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 11,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            ..._buildRulesList(
                              schoolName,
                              fontSize: _toDouble(rulesCfg['fontSize'], 10.5),
                            ),
                          ],
                        )
                      else
                        const SizedBox.shrink(),
                      if (contactCfg['visible'] == true)
                        _buildBackContactStrip(
                          schoolName,
                          showAddress: contactCfg['showAddress'] != false,
                          showPhone: contactCfg['showPhone'] != false,
                          showEmail: contactCfg['showEmail'] != false,
                        ),
                    ],
                  ),
                ),
              ),

            // TTD Kepsek di Belakang (jika targetSide == 'back')
            if (sigTargetSide == 'back') _buildCustomSignature(sigCfg),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildRulesList(String schoolName, {double fontSize = 10.5}) {
    final items = [
      'Kartu ini adalah kartu identitas resmi peserta didik $schoolName.',
      'Wajib dibawa setiap hari sekolah untuk presensi kehadiran dan perpustakaan.',
      'Kartu ini tidak boleh dipinjamkan atau dialihkan kepada pihak lain.',
      'Bila hilang atau rusak, segera melapor ke Tata Usaha sekolah.',
      'Yang menemukan kartu ini dimohon mengembalikannya ke alamat sekolah tertera di bawah.',
    ];
    return List.generate(items.length, (i) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 16,
              child: Text(
                '${i + 1}.',
                style: GoogleFonts.plusJakartaSans(fontSize: fontSize, fontWeight: FontWeight.w700, color: const Color(0xFF334155)),
              ),
            ),
            Expanded(
              child: Text(
                items[i],
                style: GoogleFonts.plusJakartaSans(fontSize: fontSize, fontWeight: FontWeight.w600, color: const Color(0xFF334155), height: 1.35),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildBackContactStrip(
    String schoolName, {
    bool showAddress = true,
    bool showPhone = true,
    bool showEmail = true,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(schoolName, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 10, color: const Color(0xFF0F172A))),
                if (showAddress)
                  Text(
                    _school['address']?.toString() ?? '-',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(fontSize: 9, color: const Color(0xFF475569)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showPhone)
                Text(_school['phone']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontSize: 9, color: const Color(0xFF334155))),
              if (showEmail)
                Text(_school['email']?.toString() ?? '-', style: GoogleFonts.plusJakartaSans(fontSize: 9, color: const Color(0xFF334155))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStandardSignature({bool alignRight = true}) {
    final city = (_school['regency']?.toString().trim().isNotEmpty == true)
        ? _school['regency'].toString().trim()
        : 'Buleleng';
    final sigUrl = ApiEndpoints.resolveMediaUrl(_school['headmaster_signature']?.toString());
    return Stack(
      clipBehavior: Clip.none,
      alignment: alignRight ? Alignment.topRight : Alignment.topCenter,
      children: [
        if (sigUrl.isNotEmpty)
          Positioned(
            top: 10,
            right: alignRight ? 0 : null,
            child: SizedBox(
              width: 120,
              height: 48,
              child: Image.network(
                sigUrl,
                fit: BoxFit.contain,
                alignment: alignRight ? Alignment.centerRight : Alignment.center,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        Column(
          crossAxisAlignment: alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$city, ${_formatTodayIndo()}', style: GoogleFonts.plusJakartaSans(fontSize: 8.5, fontWeight: FontWeight.w600, color: const Color(0xFF475569))),
            Text('Kepala Sekolah,', style: GoogleFonts.plusJakartaSans(fontSize: 9, fontWeight: FontWeight.w700, color: const Color(0xFF1E293B))),
            const SizedBox(height: 28),
            Text(
              _school['headmaster_name']?.toString() ?? 'Kepala Sekolah',
              style: GoogleFonts.plusJakartaSans(fontSize: 10, fontWeight: FontWeight.w900, decoration: TextDecoration.underline, color: const Color(0xFF020617)),
            ),
            Text(
              'NIP. ${_school['headmaster_nip'] ?? '-'}',
              style: GoogleFonts.jetBrainsMono(fontSize: 8, fontWeight: FontWeight.w600, color: const Color(0xFF475569)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStandardCardFace(String side) {
    final isPortrait = _orientation == 'portrait';
    final double w = isPortrait ? 366 : 580;
    final double h = isPortrait ? 580 : 366;
    final schoolName = _school['school_name']?.toString() ?? 'SMA Negeri 4 Singaraja';
    final logoUrl = ApiEndpoints.resolveMediaUrl(_school['logo']?.toString());
    final photoUrl = ApiEndpoints.resolveMediaUrl(widget.student['photo']?.toString());
    final studentName = (widget.student['name']?.toString() ?? '-').toUpperCase();

    if (side == 'back') {
      return Container(
        width: w,
        height: h,
        color: Colors.white,
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF0D2A4A), Color(0xFF123963), Color(0xFF1D4ED8)]),
                border: Border(bottom: BorderSide(color: Color(0xFFFBBF24), width: 2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.shield_rounded, color: Color(0xFFFBBF24), size: 15),
                  const SizedBox(width: 8),
                  Text(
                    'KETENTUAN & TATA TERTIB KARTU PELAJAR',
                    style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.5),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: _buildRulesList(schoolName, fontSize: isPortrait ? 10 : 10.5)),
                    _buildBackContactStrip(schoolName),
                  ],
                ),
              ),
            ),
            Container(
              height: 6,
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF0D2A4A), Color(0xFF2563EB), Color(0xFFFBBF24)]),
              ),
            ),
          ],
        ),
      );
    }

    // Standard Front (Landscape or Portrait)
    return Container(
      width: w,
      height: h,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFF8FAFC), Colors.white, Color(0xFFEFF6FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF0D2A4A), Color(0xFF123963), Color(0xFF1D4ED8)]),
              border: Border(bottom: BorderSide(color: Color(0xFFFBBF24), width: 2)),
            ),
            child: Row(
              children: [
                if (logoUrl.isNotEmpty) ...[
                  Container(
                    width: 44,
                    height: 44,
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                    child: Image.network(logoUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        schoolName.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.w800, fontSize: isPortrait ? 12.5 : 14.5),
                      ),
                      Text('NPSN: ${_school['npsn'] ?? '-'}', style: GoogleFonts.plusJakartaSans(color: const Color(0xFFDBEAFE), fontSize: 10, fontWeight: FontWeight.w600)),
                      Text(
                        _school['address']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(color: const Color(0xFFBFDBFE), fontSize: 9),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xFFFBBF24), borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    isPortrait ? 'KARTU' : 'KARTU PELAJAR',
                    style: GoogleFonts.plusJakartaSans(color: const Color(0xFF0D2A4A), fontWeight: FontWeight.w900, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: isPortrait
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          children: [
                            Container(
                              width: 100,
                              height: 133,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFCBD5E1), width: 2),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: photoUrl.isNotEmpty
                                  ? Image.network(photoUrl, fit: BoxFit.cover, alignment: Alignment.topCenter)
                                  : const Icon(Icons.person_rounded, size: 44, color: AppColors.textMuted),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              studentName,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w900, fontSize: 14.5, color: const Color(0xFF0F172A)),
                            ),
                          ],
                        ),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            children: [
                              _stdBioRow('NISN', widget.student['nisn']?.toString() ?? '-', mono: true),
                              _stdBioRow('NIS', widget.student['nis']?.toString() ?? '-', mono: true),
                              _stdBioRow('TTL', _formatBirthInfo()),
                              _stdBioRow('Jenis Kelamin', _formatGenderIndo(widget.student['gender'] ?? widget.student['sex'])),
                              if ((widget.student['blood_type']?.toString() ?? '').trim().isNotEmpty)
                                _stdBioRow('Gol. Darah', widget.student['blood_type'].toString()),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: QrImageView(data: _verifyUrl(), size: 80, padding: const EdgeInsets.all(2)),
                            ),
                            _buildStandardSignature(alignRight: true),
                          ],
                        ),
                        Center(child: _Code128BarcodeWidget(data: _barcodeValue(), width: 220, height: 26)),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 96,
                              height: 128,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFCBD5E1), width: 2),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: photoUrl.isNotEmpty
                                  ? Image.network(photoUrl, fit: BoxFit.cover, alignment: Alignment.topCenter)
                                  : const Icon(Icons.person_rounded, size: 42, color: AppColors.textMuted),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    studentName,
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w900, fontSize: 16, color: const Color(0xFF0F172A)),
                                  ),
                                  const SizedBox(height: 6),
                                  _stdBioRow('NISN', widget.student['nisn']?.toString() ?? '-', mono: true),
                                  _stdBioRow('NIS', widget.student['nis']?.toString() ?? '-', mono: true),
                                  _stdBioRow('Tempat, Tgl Lahir', _formatBirthInfo()),
                                  _stdBioRow('Jenis Kelamin', _formatGenderIndo(widget.student['gender'] ?? widget.student['sex'])),
                                  if ((widget.student['blood_type']?.toString() ?? '').trim().isNotEmpty)
                                    _stdBioRow('Gol. Darah', widget.student['blood_type'].toString()),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: QrImageView(data: _verifyUrl(), size: 100, padding: const EdgeInsets.all(2)),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _Code128BarcodeWidget(data: _barcodeValue(), width: 210, height: 34),
                            _buildStandardSignature(alignRight: true),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
          Container(
            height: 6,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFFFBBF24), Color(0xFF2563EB), Color(0xFF3730A3)]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stdBioRow(String label, String value, {bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 105,
            child: Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF475569))),
          ),
          const Text(': ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
          Expanded(
            child: Text(
              value.isNotEmpty ? value : '-',
              style: mono
                  ? GoogleFonts.jetBrainsMono(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF020617))
                  : GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF0F172A)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardWrapper({
    required String label,
    required String side,
    required GlobalKey boundaryKey,
    required double fitWidth,
  }) {
    final isCustom = _template != null &&
        (_template!['is_custom'] == 1 || _template!['is_custom'] == true) &&
        _template!['layout_config'] is Map<String, dynamic>;

    final cardFace = isCustom ? _buildCustomCardFace(side, _template!) : _buildStandardCardFace(side);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.w800, color: const Color(0xFF334155)),
          ),
        ),
        Center(
          child: SizedBox(
            width: fitWidth,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFCBD5E1)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 14, offset: const Offset(0, 6)),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                  child: RepaintBoundary(
                    key: boundaryKey,
                    child: cardFace,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSideTab(String id, String label) {
    final active = _activeSide == id;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeSide = id),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: active
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4, offset: const Offset(0, 1))]
                : null,
          ),
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? AppColors.primary : const Color(0xFF64748B),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.inlinePreview) {
      final isCustomInline = _template != null &&
          (_template!['is_custom'] == 1 || _template!['is_custom'] == true) &&
          _template!['layout_config'] is Map<String, dynamic>;

      if (_isLoading) {
        return Container(
          width: double.infinity,
          height: 196,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
          ),
        );
      }

      final cardFace = isCustomInline
          ? _buildCustomCardFace('front', _template!)
          : _buildStandardCardFace('front');

      return LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
          final fitWidth = _orientation == 'portrait' ? maxW.clamp(200.0, 240.0) : maxW;
          return Center(
            child: SizedBox(
              width: fitWidth,
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.1),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: FittedBox(
                      fit: BoxFit.fitWidth,
                      alignment: Alignment.topCenter,
                      child: MediaQuery(
                        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                        child: cardFace,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    final screen = MediaQuery.sizeOf(context);
    final isWide = screen.width >= 600;
    final hInset = isWide ? 24.0 : 10.0;
    final vInset = isWide ? 20.0 : 14.0;
    final dialogW = (screen.width - (hInset * 2)).clamp(300.0, 820.0);
    final dialogH = (screen.height - (vInset * 2)).clamp(440.0, screen.height * 0.92);
    final isCustom = _template != null && (_template!['is_custom'] == 1 || _template!['is_custom'] == true);

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(horizontal: hInset, vertical: vInset),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: dialogW,
        height: dialogH,
        child: Column(
          children: [
            // Header Modal
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [AppColors.primaryDark, AppColors.primary]),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.badge_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'Kartu Pelajar (E-Card)',
                                style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: isCustom ? const Color(0xFFF59E0B) : const Color(0xFF10B981),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                isCustom ? 'KUSTOM' : 'STANDAR',
                                style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${widget.student['name'] ?? '-'} • Format ${_orientation == 'portrait' ? 'Portrait' : 'Landscape'} (CR-80)',
                          style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.85), fontSize: 11),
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

            // Toolbar Sisi & Orientasi
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE2E8F0),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              _buildSideTab('both', 'Dua Sisi'),
                              _buildSideTab('front', 'Depan'),
                              _buildSideTab('back', 'Belakang'),
                            ],
                          ),
                        ),
                      ),
                      if (_orientationMode == 'both') ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE2E8F0),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => _switchOrientation('landscape'),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: _orientation == 'landscape' ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.crop_landscape_rounded,
                                    size: 16,
                                    color: _orientation == 'landscape' ? AppColors.primary : const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => _switchOrientation('portrait'),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: _orientation == 'portrait' ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.crop_portrait_rounded,
                                    size: 16,
                                    color: _orientation == 'portrait' ? AppColors.primary : const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

            // Area Pratinjau Kartu
            Expanded(
              child: Container(
                width: double.infinity,
                color: const Color(0xFFE2E8F0),
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final pad = isWide ? 20.0 : 12.0;
                          final maxCardW = _orientation == 'portrait' ? 366.0 : 600.0;
                          final fitWidth = (constraints.maxWidth - (pad * 2)).clamp(240.0, maxCardW);

                          return SingleChildScrollView(
                            padding: EdgeInsets.all(pad),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Info integrasi QR & Barcode
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  margin: const EdgeInsets.only(bottom: 14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.verified_user_rounded, size: 18, color: AppColors.primary),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Dilengkapi QR Code verifikasi resmi & Barcode 1D perpustakaan sekolah.',
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF1E3A8A), fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_activeSide == 'both' || _activeSide == 'front') ...[
                                  _buildCardWrapper(
                                    label: 'TAMPILAN DEPAN',
                                    side: 'front',
                                    boundaryKey: _frontBoundaryKey,
                                    fitWidth: fitWidth,
                                  ),
                                  if (_activeSide == 'both') const SizedBox(height: 18),
                                ],
                                if (_activeSide == 'both' || _activeSide == 'back')
                                  _buildCardWrapper(
                                    label: 'TAMPILAN BELAKANG',
                                    side: 'back',
                                    boundaryKey: _backBoundaryKey,
                                    fitWidth: fitWidth,
                                  ),
                              ],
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

            // Footer Modal: Tombol Download Kartu Pelajar PDF Siap Cetak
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
                  onPressed: (_isDownloading || _isLoading) ? null : _handleDownloadPdf,
                  icon: _isDownloading
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                        )
                      : const Icon(Icons.download_rounded, size: 19),
                  label: Text(
                    _isDownloading ? 'Menyiapkan PDF...' : 'Download Kartu Pelajar (PDF)',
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

/// Widget Pure-Dart CODE128 1D Barcode (Zero Native Plugin)
class _Code128BarcodeWidget extends StatelessWidget {
  final String data;
  final double width;
  final double height;

  const _Code128BarcodeWidget({
    required this.data,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final safeData = data.trim().isNotEmpty ? data.trim() : '00000000';
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _Code128Painter(safeData),
        size: Size(width, height),
      ),
    );
  }
}

class _Code128Painter extends CustomPainter {
  final String data;

  _Code128Painter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    try {
      final barcode = bc.Barcode.code128();
      final elements = barcode.make(
        data,
        width: size.width,
        height: size.height,
        drawText: false,
      );
      final paint = Paint()
        ..color = const Color(0xFF0F172A)
        ..style = PaintingStyle.fill;

      for (final elem in elements) {
        if (elem is bc.BarcodeBar && elem.black) {
          canvas.drawRect(
            Rect.fromLTWH(elem.left, elem.top, elem.width, elem.height),
            paint,
          );
        }
      }
    } catch (_) {}
  }

  @override
  bool shouldRepaint(covariant _Code128Painter oldDelegate) => oldDelegate.data != data;
}
