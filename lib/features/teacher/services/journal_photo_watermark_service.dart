import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';

class JournalLocationData {
  final double latitude;
  final double longitude;
  final int accuracy;
  final String address;

  const JournalLocationData({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.address,
  });
}

class SchoolWatermarkInfo {
  final String locationName;
  final String? logoUrl;

  const SchoolWatermarkInfo({
    required this.locationName,
    this.logoUrl,
  });
}

class JournalPhotoWatermarkService {
  static const List<String> _daysIndo = [
    'Minggu',
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
  ];

  static const List<String> _monthsIndo = [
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

  /// Format SQL timestamp standar: YYYY-MM-DD HH:mm:ss
  static String formatSqlTimestamp(DateTime dt) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${pad(dt.month)}-${pad(dt.day)} ${pad(dt.hour)}:${pad(dt.minute)}:${pad(dt.second)}';
  }

  /// Format timestamp tampilan bahasa Indonesia (misal: Jumat, 27 November 2026 • 13:45:12)
  static String formatDisplayTimestamp(DateTime dt) {
    String pad(int n) => n.toString().padLeft(2, '0');
    final dayName = _daysIndo[dt.weekday % 7];
    final monthName = (dt.month >= 1 && dt.month <= 12) ? _monthsIndo[dt.month] : '${dt.month}';
    return '$dayName, ${dt.day} $monthName ${dt.year} • ${pad(dt.hour)}:${pad(dt.minute)}:${pad(dt.second)}';
  }

  /// Ambil profil sekolah (nama, kecamatan/kabupaten, dan logo) untuk watermark
  static Future<SchoolWatermarkInfo> fetchSchoolInfo() async {
    try {
      final res = await ApiService.get(ApiEndpoints.schoolProfile).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final parts = <String>[];
          final name = (data['school_name'] ?? '').toString().trim();
          final district = (data['district'] ?? '').toString().trim();
          final regency = (data['regency'] ?? '').toString().trim();
          if (name.isNotEmpty) parts.add(name);
          if (district.isNotEmpty) {
            parts.add(district);
          } else if (regency.isNotEmpty) {
            parts.add(regency);
          }
          final logo = (data['logo'] ?? '').toString().trim();
          return SchoolWatermarkInfo(
            locationName: parts.isNotEmpty ? parts.join(', ') : 'Area Sekolah',
            logoUrl: logo.isNotEmpty ? logo : null,
          );
        }
      }
    } catch (e) {
      debugPrint('Info: gagal mengambil school-profile untuk watermark: $e');
    }
    return const SchoolWatermarkInfo(locationName: 'Area Sekolah');
  }

  /// Ambil koordinat GPS aktual dari perangkat HP & konversi ke alamat jalan/wilayah via backend
  static Future<({JournalLocationData? data, String? warning})> captureGPS() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return (data: null, warning: 'Layanan Lokasi (GPS) HP sedang mati. Aktifkan GPS agar lokasi akurat tercatat.');
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        return (data: null, warning: 'Izin akses lokasi (GPS) ditolak. Foto disimpan dengan lokasi default sekolah.');
      }

      if (permission == LocationPermission.deniedForever) {
        return (
          data: null,
          warning: 'Izin lokasi diblokir permanen. Aktifkan izin lokasi di Pengaturan Aplikasi HP Anda.'
        );
      }

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        );
      } catch (e) {
        debugPrint('GPS high accuracy timeout/error, trying last known position: $e');
        pos = await Geolocator.getLastKnownPosition();
      }

      if (pos == null) {
        return (data: null, warning: 'Sinyal GPS tidak terdeteksi di dalam ruangan. Menggunakan lokasi default sekolah.');
      }

      final lat = pos.latitude;
      final lng = pos.longitude;
      final acc = pos.accuracy.round();
      String realAddress = 'Lat: ${lat.toStringAsFixed(6)}, Lng: ${lng.toStringAsFixed(6)}';

      // Panggil endpoint backend reverse-geocode (sama persis dengan versi Web)
      try {
        final geoRes = await ApiService.get(ApiEndpoints.reverseGeocode(lat, lng))
            .timeout(const Duration(seconds: 7));
        if (geoRes.statusCode == 200) {
          final geoData = jsonDecode(geoRes.body);
          if (geoData is Map<String, dynamic>) {
            final addr = (geoData['address'] ?? '').toString().trim();
            if (addr.isNotEmpty) {
              realAddress = addr;
            }
          }
        }
      } catch (e) {
        debugPrint('Reverse geocode fallback to lat/lng: $e');
      }

      return (
        data: JournalLocationData(
          latitude: lat,
          longitude: lng,
          accuracy: acc,
          address: realAddress,
        ),
        warning: null,
      );
    } catch (e) {
      debugPrint('captureGPS exception: $e');
      return (data: null, warning: 'Gagal membaca GPS perangkat ($e).');
    }
  }

  static Future<ui.Image?> _loadNetworkUiImage(String url) async {
    try {
      final resolved = ApiEndpoints.resolveMediaUrl(url);
      if (resolved.isEmpty) return null;

      Uint8List? bytes;
      if (resolved.startsWith('data:image')) {
        final idx = resolved.indexOf(',');
        if (idx != -1) {
          bytes = base64Decode(resolved.substring(idx + 1));
        }
      } else {
        final res = await http.get(Uri.parse(resolved)).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          bytes = res.bodyBytes;
        }
      }
      if (bytes == null || bytes.isEmpty) return null;
      return await _decodeUiImage(bytes);
    } catch (e) {
      debugPrint('Info: gagal memuat gambar watermark ($url): $e');
      return null;
    }
  }

  static Future<ui.Image> _decodeUiImage(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  /// Menggambar teks dengan garis tepi hitam pekat (stroke + fill) persis seperti drawOutlinedText di Web
  static Size _drawOutlinedText(
    Canvas canvas, {
    required String text,
    required Offset offset,
    required Color fillColor,
    required double fontSize,
    required double strokeWidth,
    double? maxWidth,
    int maxLines = 1,
    String? fontFamily,
  }) {
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black;

    final strokeTp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          fontFamily: fontFamily,
          foreground: strokePaint,
          height: 1.15,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: '...',
    );

    final fillTp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          fontFamily: fontFamily,
          color: fillColor,
          height: 1.15,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: '...',
    );

    if (maxWidth != null && maxWidth > 0) {
      strokeTp.layout(maxWidth: maxWidth);
      fillTp.layout(maxWidth: maxWidth);
    } else {
      strokeTp.layout();
      fillTp.layout();
    }

    strokeTp.paint(canvas, offset);
    fillTp.paint(canvas, offset);
    return fillTp.size;
  }

  static Size _measureText(
    String text, {
    required double fontSize,
    double? maxWidth,
    int maxLines = 1,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          height: 1.15,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: '...',
    );
    if (maxWidth != null && maxWidth > 0) {
      tp.layout(maxWidth: maxWidth);
    } else {
      tp.layout();
    }
    return tp.size;
  }

  /// Menanamkan watermark timestamp, nama guru, mapel+kelas, alamat GPS aktual, logo sekolah,
  /// dan peta mini lokasi langsung ke piksel foto — persis 100% seperti versi Web NextSiak!
  static Future<Uint8List> applyWatermarkToPhoto({
    required Uint8List rawBytes,
    required String teacherFormattedName,
    required String subjectClassInfo,
    required DateTime captureDateTime,
    required JournalLocationData? coords,
    required SchoolWatermarkInfo schoolInfo,
  }) async {
    final baseImg = await _decodeUiImage(rawBytes);

    const double maxDim = 1280;
    double width = baseImg.width.toDouble();
    double height = baseImg.height.toDouble();

    if (width > maxDim || height > maxDim) {
      if (width > height) {
        height = (height * maxDim / width).roundToDouble();
        width = maxDim;
      } else {
        width = (width * maxDim / height).roundToDouble();
        height = maxDim;
      }
    }

    // Muat Logo Sekolah dan Peta Mini Statis secara paralel dari backend
    final logoFuture = (schoolInfo.logoUrl != null && schoolInfo.logoUrl!.isNotEmpty)
        ? _loadNetworkUiImage(schoolInfo.logoUrl!)
        : Future<ui.Image?>.value(null);
    final mapFuture = (coords != null)
        ? _loadNetworkUiImage(ApiEndpoints.staticMap(coords.latitude, coords.longitude, w: 240, h: 160))
        : Future<ui.Image?>.value(null);

    final loadedImages = await Future.wait([logoFuture, mapFuture]);
    final logoImg = loadedImages[0];
    final mapImg = loadedImages[1];

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

    // 1. Gambar foto asli resolusi optimal
    canvas.drawImageRect(
      baseImg,
      Rect.fromLTWH(0, 0, baseImg.width.toDouble(), baseImg.height.toDouble()),
      Rect.fromLTWH(0, 0, width, height),
      Paint()..filterQuality = FilterQuality.high,
    );

    // 2. Skala proporsional relatif terhadap lebar canvas (acuan 1150px seperti Web)
    final double s = (width / 1150.0).clamp(0.65, 1.4);

    // 3. Gradien gelap lembut di bagian bawah agar teks watermark selalu tajam & kontras
    final double gradTop = height - height * 0.45;
    final gradPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, gradTop),
        Offset(0, height),
        [
          const Color(0x00000000),
          const Color(0x38000000), // 0.22 opacity
          const Color(0xA6000000), // 0.65 opacity
        ],
        const [0.0, 0.35, 1.0],
      );
    canvas.drawRect(Rect.fromLTWH(0, gradTop, width, height * 0.45), gradPaint);

    // 4. PETA MINI LOKASI (Pojok Kanan Bawah — sama persis Web)
    double mapReservedLeft = width - (30 * s);
    if (mapImg != null && coords != null) {
      final double mapW = (210 * s).roundToDouble();
      final double mapH = (145 * s).roundToDouble();
      final double mapX = width - mapW - (30 * s).roundToDouble();
      final double mapY = height - mapH - (25 * s).roundToDouble();
      final double radius = (12 * s).roundToDouble();
      final mapRect = Rect.fromLTWH(mapX, mapY, mapW, mapH);
      final mapRRect = RRect.fromRectAndRadius(mapRect, Radius.circular(radius));

      mapReservedLeft = mapX - (18 * s);

      // Drop shadow di belakang peta mini
      canvas.drawRRect(
        mapRRect.shift(Offset(0, 3 * s)),
        Paint()
          ..color = const Color(0xA6000000)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6 * s),
      );
      canvas.drawRRect(mapRRect, Paint()..color = Colors.white);

      // Gambar peta di dalam clip rounded rect
      canvas.save();
      canvas.clipRRect(mapRRect);
      canvas.drawImageRect(
        mapImg,
        Rect.fromLTWH(0, 0, mapImg.width.toDouble(), mapImg.height.toDouble()),
        mapRect,
        Paint()..filterQuality = FilterQuality.high,
      );

      // Bar gelap bawah peta mini berisi koordinat GPS
      final double stripH = (24 * s).roundToDouble();
      canvas.drawRect(
        Rect.fromLTWH(mapX, mapY + mapH - stripH, mapW, stripH),
        Paint()..color = const Color(0xE00F172A),
      );

      final coordStr = '${coords.latitude.toStringAsFixed(4)}, ${coords.longitude.toStringAsFixed(4)}';
      final coordTp = TextPainter(
        text: TextSpan(
          text: coordStr,
          style: TextStyle(
            fontSize: (11 * s).clamp(9.0, 16.0),
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
            color: const Color(0xFF38BDF8),
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '...',
      )..layout(maxWidth: mapW - 8);
      coordTp.paint(
        canvas,
        Offset(
          mapX + (mapW - coordTp.width) / 2,
          mapY + mapH - stripH + (stripH - coordTp.height) / 2,
        ),
      );
      canvas.restore();

      // Border putih elegan
      canvas.drawRRect(
        mapRRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white
          ..strokeWidth = math.max(2.0, 2.5 * s),
      );
    }

    // 5. STACK TEKS & LOGO (Pojok Kiri Bawah — dibangun dari bawah ke atas agar rapi tanpa tabrakan)
    final double leftX = (35 * s).roundToDouble();
    final double maxTextWidth = math.max(width * 0.45, mapReservedLeft - leftX);
    double curBottomY = height - (25 * s).roundToDouble();

    // Line 4 (Paling Bawah): ALAMAT LOKASI AKTUAL GPS
    final String realLocation = (coords != null && coords.address.isNotEmpty)
        ? coords.address
        : schoolInfo.locationName;
    final String locText = '📍 $realLocation';
    final double locFontSize = (20 * s).roundToDouble();
    final locSize = _measureText(locText, fontSize: locFontSize, maxWidth: maxTextWidth, maxLines: 2);
    final double locTopY = curBottomY - locSize.height;
    _drawOutlinedText(
      canvas,
      text: locText,
      offset: Offset(leftX, locTopY),
      fillColor: const Color(0xFF38BDF8), // Sky blue persis Web
      fontSize: locFontSize,
      strokeWidth: 3.5 * s,
      maxWidth: maxTextWidth,
      maxLines: 2,
    );
    curBottomY = locTopY - (6 * s);

    // Line 3: MATA PELAJARAN & KELAS
    final double subjFontSize = (24 * s).roundToDouble();
    final subjSize = _measureText(subjectClassInfo, fontSize: subjFontSize, maxWidth: maxTextWidth, maxLines: 1);
    final double subjTopY = curBottomY - subjSize.height;
    _drawOutlinedText(
      canvas,
      text: subjectClassInfo,
      offset: Offset(leftX, subjTopY),
      fillColor: const Color(0xFFFACC15), // Kuning/Gold cerah persis Web
      fontSize: subjFontSize,
      strokeWidth: 4.0 * s,
      maxWidth: maxTextWidth,
      maxLines: 1,
    );
    curBottomY = subjTopY - (4 * s);

    // Line 2: NAMA LENGKAP GURU (BESERTA GELAR)
    final double teacherFontSize = (26 * s).roundToDouble();
    final teacherSize =
        _measureText(teacherFormattedName, fontSize: teacherFontSize, maxWidth: maxTextWidth, maxLines: 1);
    final double teacherTopY = curBottomY - teacherSize.height;
    _drawOutlinedText(
      canvas,
      text: teacherFormattedName,
      offset: Offset(leftX, teacherTopY),
      fillColor: const Color(0xFFFACC15), // Kuning/Gold cerah persis Web
      fontSize: teacherFontSize,
      strokeWidth: 4.0 * s,
      maxWidth: maxTextWidth,
      maxLines: 1,
    );
    curBottomY = teacherTopY - (8 * s);

    // Line 1: JAM BESAR (HH:mm) | TANGGAL (DD/MM/YYYY) & HARI
    String pad(int n) => n.toString().padLeft(2, '0');
    final String timeText = '${pad(captureDateTime.hour)}:${pad(captureDateTime.minute)}';
    final String dateText = '${pad(captureDateTime.day)}/${pad(captureDateTime.month)}/${captureDateTime.year}';
    final String dayText = _daysIndo[captureDateTime.weekday % 7];

    final double clockFontSize = (62 * s).roundToDouble();
    final clockSize = _measureText(timeText, fontSize: clockFontSize);
    final double clockTopY = curBottomY - clockSize.height;

    _drawOutlinedText(
      canvas,
      text: timeText,
      offset: Offset(leftX, clockTopY),
      fillColor: Colors.white,
      fontSize: clockFontSize,
      strokeWidth: 6.0 * s,
    );

    // Garis Pemisah Kuning/Gold Tegak (|)
    final double barX = leftX + clockSize.width + (12 * s);
    final double barW = math.max(3.0, 4.5 * s);
    final double barH = (52 * s).roundToDouble();
    final double barY = clockTopY + (clockSize.height - barH) / 2;
    canvas.drawRect(
      Rect.fromLTWH(barX, barY, barW, barH),
      Paint()..color = const Color(0xFFF59E0B), // Gold / Amber persis Web
    );

    // Tanggal & Hari di kanan garis pemisah
    final double dateX = barX + barW + (10 * s);
    final double dateFontSize = (24 * s).roundToDouble();
    final double dayFontSize = (22 * s).roundToDouble();
    final dateSize = _measureText(dateText, fontSize: dateFontSize);
    final daySize = _measureText(dayText, fontSize: dayFontSize);
    final double totalDateBlockH = dateSize.height + daySize.height + (2 * s);
    final double dateTopY = clockTopY + (clockSize.height - totalDateBlockH) / 2;

    _drawOutlinedText(
      canvas,
      text: dateText,
      offset: Offset(dateX, dateTopY),
      fillColor: Colors.white,
      fontSize: dateFontSize,
      strokeWidth: 3.5 * s,
    );
    _drawOutlinedText(
      canvas,
      text: dayText,
      offset: Offset(dateX, dateTopY + dateSize.height + (2 * s)),
      fillColor: Colors.white,
      fontSize: dayFontSize,
      strokeWidth: 3.5 * s,
    );

    // Line 0: LOGO SEKOLAH (Di atas Jam Besar)
    if (logoImg != null) {
      final double logoSize = (72 * s).roundToDouble();
      final double logoY = math.max(16.0, clockTopY - logoSize - (8 * s));
      final logoRect = Rect.fromLTWH(leftX, logoY, logoSize, logoSize);

      canvas.drawImageRect(
        logoImg,
        Rect.fromLTWH(0, 0, logoImg.width.toDouble(), logoImg.height.toDouble()),
        logoRect,
        Paint()..filterQuality = FilterQuality.high,
      );
    }

    final picture = recorder.endRecording();
    final renderedImage = await picture.toImage(width.round(), height.round());
    final byteData = await renderedImage.toByteData(format: ui.ImageByteFormat.png);

    baseImg.dispose();
    logoImg?.dispose();
    mapImg?.dispose();
    renderedImage.dispose();

    if (byteData == null) {
      return rawBytes;
    }
    return byteData.buffer.asUint8List();
  }
}
