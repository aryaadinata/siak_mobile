import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/utils/pdf_download_helper.dart';

class BkAcademicYearInfo {
  final int? id;
  final String label;
  const BkAcademicYearInfo({this.id, this.label = 'Tahun Ajaran Aktif'});
}

class BkStudentOption {
  final int id;
  final String name;
  final String nis;
  final String nisn;
  final int? classId;
  final String className;
  final String photo;
  final String parentName;
  final String parentRelation;
  final String parentPhone;
  final String parentAddress;
  final bool isAssigned;

  const BkStudentOption({
    required this.id,
    required this.name,
    required this.nis,
    this.nisn = '',
    this.classId,
    required this.className,
    this.photo = '',
    this.parentName = '',
    this.parentRelation = 'Orang Tua (Ayah & Ibu)',
    this.parentPhone = '',
    this.parentAddress = '',
    this.isAssigned = true,
  });
}

class BkHelper {
  static int asInt(dynamic v, [int fallback = 0]) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is double) return v.round();
    return int.tryParse(v.toString().trim()) ?? fallback;
  }

  static double asDouble(dynamic v, [double fallback = 0.0]) {
    if (v == null) return fallback;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim()) ?? fallback;
  }

  static String cleanStr(dynamic v, [String fallback = '']) {
    final s = v?.toString().trim() ?? '';
    if (s.isEmpty || s == '-' || s.toLowerCase() == 'null') return fallback;
    return s;
  }

  static String todayIso() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  static String formatDateIndo(String? dateStr, {bool longMonth = false}) {
    if (dateStr == null || dateStr.trim().isEmpty) return '-';
    final raw = dateStr.trim();
    final datePart = raw.length >= 10 ? raw.substring(0, 10) : raw;
    final parts = datePart.split('-');
    if (parts.length != 3) return raw;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null || m < 1 || m > 12) return raw;

    const shortMonths = [
      '', 'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    const fullMonths = [
      '', 'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
      'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
    ];
    final mLabel = longMonth ? fullMonths[m] : shortMonths[m];
    return '$d $mLabel $y';
  }

  static Future<BkAcademicYearInfo> fetchActiveAcademicYear() async {
    try {
      final res = await ApiService.get(ApiEndpoints.activeAcademicYear);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final inner = decoded['data'] is Map<String, dynamic>
              ? decoded['data'] as Map<String, dynamic>
              : decoded;
          final id = asInt(inner['id'], 0);
          final year = inner['year']?.toString() ?? '';
          final sem = inner['semester']?.toString() ?? '';
          final label = year.isNotEmpty
              ? (sem.isNotEmpty ? '$year ($sem)' : year)
              : 'Tahun Ajaran Aktif';
          return BkAcademicYearInfo(id: id > 0 ? id : null, label: label);
        }
      }
    } catch (_) {}
    return const BkAcademicYearInfo();
  }

  static Future<Map<String, dynamic>> fetchSchoolProfile() async {
    try {
      final res = await ApiService.get(ApiEndpoints.schoolProfile);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded['data'] is Map<String, dynamic>
              ? Map<String, dynamic>.from(decoded['data'])
              : decoded;
        }
      }
    } catch (_) {}
    return {};
  }

  static Future<List<BkStudentOption>> fetchStudentOptions({
    String? teacherId,
    int? academicYearId,
    bool allSchoolStudents = false,
  }) async {
    List<dynamic> rawList = [];

    Future<List<dynamic>> tryFetchCounselingStudents({String? tid, int? ayId, bool includeAll = false}) async {
      try {
        final res = await ApiService.get(
          ApiEndpoints.counselingClassesStudents(
            teacherId: tid,
            academicYearId: ayId,
            includeAll: includeAll,
          ),
        );
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic> && decoded['students'] is List) {
            return decoded['students'] as List<dynamic>;
          }
        }
      } catch (_) {}
      return [];
    }

    if (allSchoolStudents) {
      // Ambil seluruh siswa aktif sekolah (termasuk kelas non-binaan), dengan siswa binaan di urutan teratas
      rawList = await tryFetchCounselingStudents(tid: teacherId, ayId: academicYearId, includeAll: true);
      if (rawList.isEmpty && academicYearId != null) {
        rawList = await tryFetchCounselingStudents(tid: teacherId, includeAll: true);
      }
      if (rawList.isEmpty) {
        rawList = await tryFetchCounselingStudents(ayId: academicYearId);
      }
    } else {
      // Ambil HANYA siswa dari kelas binaan Guru BK yang ditugaskan
      if (teacherId != null && teacherId.isNotEmpty) {
        rawList = await tryFetchCounselingStudents(tid: teacherId, ayId: academicYearId);
        if (rawList.isEmpty && academicYearId != null) {
          rawList = await tryFetchCounselingStudents(tid: teacherId);
        }
      } else {
        rawList = await tryFetchCounselingStudents(ayId: academicYearId);
      }
    }

    if (rawList.isEmpty && (allSchoolStudents || teacherId == null || teacherId.isEmpty)) {
      try {
        final res = await ApiService.get(
          ApiEndpoints.studentsList(academicYearId: academicYearId),
        );
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is List) {
            rawList = decoded;
          } else if (decoded is Map<String, dynamic>) {
            rawList = (decoded['data'] ?? decoded['students'] ?? []) as List<dynamic>;
          }
        }
      } catch (_) {}
    }

    return rawList.whereType<Map<String, dynamic>>().map((s) {
      return BkStudentOption(
        id: asInt(s['id']),
        name: cleanStr(s['name'], 'Siswa'),
        nis: cleanStr(s['nis'] ?? s['studentId'], '-'),
        nisn: cleanStr(s['nisn']),
        classId: s['class_id'] != null ? asInt(s['class_id']) : null,
        className: cleanStr(s['class_name'] ?? s['class'], '-'),
        photo: s['photo']?.toString() ?? '',
        parentName: cleanStr(s['parent_name']),
        parentRelation: cleanStr(s['parent_relation'], 'Orang Tua (Ayah & Ibu)'),
        parentPhone: cleanStr(s['parent_phone']),
        parentAddress: cleanStr(s['parent_address']),
        isAssigned: s['is_assigned'] != false,
      );
    }).where((s) => s.id > 0).toList();
  }

  static Future<Map<String, dynamic>?> fetchStudentSummary(int studentId) async {
    try {
      final res = await ApiService.get(
        ApiEndpoints.counselingLetterStudentSummary(studentId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {}
    return null;
  }

  // =========================================================================
  // EKSPOR PDF RESMI LAYANAN BK (BAP KONSELING, HOME VISIT, SURAT SP/SPO/SKR)
  // =========================================================================
  static pw.Widget _pdfKopSekolah(Map<String, dynamic> school, String docTitle, String docNumber) {
    final schoolName = cleanStr(school['school_name'] ?? school['name'], 'SEKOLAH MENENGAH').toUpperCase();
    final address = cleanStr(school['address'], 'Alamat Sekolah');
    final phone = cleanStr(school['phone']);
    final email = cleanStr(school['email']);
    final npsn = cleanStr(school['npsn']);
    final contactParts = <String>[
      if (npsn.isNotEmpty) 'NPSN: $npsn',
      if (phone.isNotEmpty) 'Telp: $phone',
      if (email.isNotEmpty) 'Email: $email',
    ];

    return pw.Column(
      children: [
        pw.Text(
          schoolName,
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          textAlign: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          address,
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
          textAlign: pw.TextAlign.center,
        ),
        if (contactParts.isNotEmpty)
          pw.Text(
            contactParts.join('  |  '),
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
            textAlign: pw.TextAlign.center,
          ),
        pw.SizedBox(height: 6),
        pw.Container(height: 1.8, color: PdfColors.black),
        pw.SizedBox(height: 1.5),
        pw.Container(height: 0.6, color: PdfColors.black),
        pw.SizedBox(height: 12),
        pw.Text(
          docTitle.toUpperCase(),
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            decoration: pw.TextDecoration.underline,
          ),
          textAlign: pw.TextAlign.center,
        ),
        if (docNumber.isNotEmpty) ...[
          pw.SizedBox(height: 3),
          pw.Text(
            'Nomor: $docNumber',
            style: const pw.TextStyle(fontSize: 9.5),
            textAlign: pw.TextAlign.center,
          ),
        ],
        pw.SizedBox(height: 12),
      ],
    );
  }

  static pw.Widget _pdfInfoRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 135,
            child: pw.Text(label, style: const pw.TextStyle(fontSize: 9.5)),
          ),
          pw.Text(': ', style: const pw.TextStyle(fontSize: 9.5)),
          pw.Expanded(
            child: pw.Text(
              value.isEmpty ? '-' : value,
              style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _pdfBoxSection(String heading, String body) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400, width: 0.7),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            heading,
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.grey800),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            body.trim().isEmpty ? '-' : body.trim(),
            style: const pw.TextStyle(fontSize: 9.5, lineSpacing: 2),
          ),
        ],
      ),
    );
  }

  static Future<String> exportCounselingRecordPdf(
    Map<String, dynamic> record,
    Map<String, dynamic> school,
  ) async {
    final pdf = pw.Document();
    final bapNo = cleanStr(record['bap_number'], 'LK-BK');
    final city = cleanStr(school['city'] ?? school['district'], 'Tempat');
    final dateIndo = formatDateIndo(record['date']?.toString(), longMonth: true);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (ctx) => [
          _pdfKopSekolah(school, 'CATATAN LAYANAN BIMBINGAN DAN KONSELING', bapNo),
          _pdfInfoRow('Nama Peserta Didik', cleanStr(record['student_name'], '-')),
          _pdfInfoRow('NIS / Kelas', '${cleanStr(record['student_nis'], '-')} / ${cleanStr(record['class_name'], '-')}'),
          _pdfInfoRow('Tanggal / Waktu', '$dateIndo • ${cleanStr(record['session_time'], '-')}'),
          _pdfInfoRow('Tempat Pelaksanaan', cleanStr(record['location'], 'Ruang BK')),
          _pdfInfoRow('Jenis & Bidang Layanan', '${cleanStr(record['session_type'], 'Individu')} • ${cleanStr(record['category'], '-')}'),
          _pdfInfoRow('Sumber Rujukan', cleanStr(record['referral_source'], '-')),
          _pdfInfoRow('Pihak yang Hadir', cleanStr(record['attendees'], '-')),
          _pdfInfoRow('Status & Kerahasiaan', '${cleanStr(record['status'], '-')} (${cleanStr(record['confidentiality'], '-')})'),
          pw.SizedBox(height: 10),
          _pdfBoxSection('1. Pokok Permasalahan / Topik Layanan', cleanStr(record['problem_summary'])),
          _pdfBoxSection('2. Tanggapan / Pernyataan Peserta Didik', cleanStr(record['student_statement'])),
          _pdfBoxSection('3. Hasil Konseling & Kesepakatan', cleanStr(record['counseling_result'])),
          _pdfBoxSection('4. Rencana Tindak Lanjut & Pemantauan', cleanStr(record['follow_up_plan'])),
          pw.SizedBox(height: 18),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.Text('Peserta Didik (Konseli),', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 44),
                  pw.Text(
                    cleanStr(record['student_name'], '............................'),
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
              pw.Column(
                children: [
                  pw.Text('$city, $dateIndo', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.Text('Guru Bimbingan & Konseling,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 36),
                  pw.Text(
                    cleanStr(record['counselor_name'], 'Guru BK'),
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final safeName = bapNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return PdfDownloadHelper.saveOrSharePdf(
      bytes: bytes,
      fileName: 'Catatan_Konseling_$safeName.pdf',
      documentLabel: 'Catatan Konseling',
    );
  }

  static Future<String> exportHomeVisitPdf(
    Map<String, dynamic> visit,
    Map<String, dynamic> school,
  ) async {
    final pdf = pw.Document();
    final code = cleanStr(visit['visit_code'], 'HV-BK');
    final city = cleanStr(school['city'] ?? school['district'], 'Tempat');
    final dateIndo = formatDateIndo(visit['visit_date']?.toString(), longMonth: true);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (ctx) => [
          _pdfKopSekolah(school, 'LAPORAN KUNJUNGAN RUMAH (HOME VISIT) BK', code),
          _pdfInfoRow('Nama Peserta Didik', cleanStr(visit['student_name'], '-')),
          _pdfInfoRow('NIS / Kelas', '${cleanStr(visit['student_nis'], '-')} / ${cleanStr(visit['class_name'], '-')}'),
          _pdfInfoRow('Tanggal / Waktu', '$dateIndo • ${cleanStr(visit['visit_time'], '-')}'),
          _pdfInfoRow('Bidang / Kategori', cleanStr(visit['category'], '-')),
          _pdfInfoRow('Petugas Kunjungan', cleanStr(visit['officers'], cleanStr(visit['counselor_name'], 'Guru BK'))),
          _pdfInfoRow('Orang Tua / Wali Ditemui', '${cleanStr(visit['parent_met'], '-')} (${cleanStr(visit['parent_relation'], '-')})'),
          _pdfInfoRow('Kontak Orang Tua', cleanStr(visit['parent_phone'], '-')),
          _pdfInfoRow('Alamat Kunjungan', cleanStr(visit['visit_address'], '-')),
          _pdfInfoRow('Status Pelaksanaan', cleanStr(visit['status'], '-')),
          pw.SizedBox(height: 10),
          _pdfBoxSection('1. Tujuan & Latar Belakang Kunjungan', cleanStr(visit['visit_purpose'])),
          _pdfBoxSection('2. Catatan Observasi Kondisi Rumah / Keluarga', cleanStr(visit['observation_notes'])),
          _pdfBoxSection('3. Hasil Wawancara & Kesepakatan Bersama', cleanStr(visit['interview_result'])),
          _pdfBoxSection('4. Rencana Tindak Lanjut & Pemantauan', cleanStr(visit['follow_up_plan'])),
          pw.SizedBox(height: 18),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.Text('Orang Tua / Wali Murid,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 44),
                  pw.Text(
                    cleanStr(visit['parent_met'], '............................'),
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
              pw.Column(
                children: [
                  pw.Text('$city, $dateIndo', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.Text('Guru Bimbingan & Konseling,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 36),
                  pw.Text(
                    cleanStr(visit['counselor_name'], 'Guru BK'),
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final safeName = code.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return PdfDownloadHelper.saveOrSharePdf(
      bytes: bytes,
      fileName: 'Home_Visit_$safeName.pdf',
      documentLabel: 'Laporan Home Visit',
    );
  }

  static Future<String> exportCounselingLetterPdf(
    Map<String, dynamic> letter,
    Map<String, dynamic> school,
  ) async {
    final pdf = pw.Document();
    final letterType = cleanStr(letter['letter_type'], 'warning');
    final letterNo = cleanStr(letter['letter_number'], 'BK');
    final warningLevel = cleanStr(letter['warning_level'], 'SP 1');
    final city = cleanStr(school['city'] ?? school['district'], 'Tempat');
    final dateIndo = formatDateIndo(letter['date']?.toString(), longMonth: true);
    final headmaster = cleanStr(school['headmaster_name'], 'Kepala Sekolah');
    final violations = (letter['violations'] is List) ? (letter['violations'] as List) : [];

    String docTitle;
    String introText;
    if (letterType == 'parent_call') {
      docTitle = 'SURAT PEMANGGILAN ORANG TUA / WALI MURID';
      introText =
          'Dengan hormat, mengharap kehadiran Bapak/Ibu Orang Tua/Wali dari peserta didik di bawah ini untuk hadir ke sekolah guna musyawarah pembinaan peserta didik:';
    } else if (letterType == 'home_visit') {
      docTitle = 'SURAT PEMBERITAHUAN KUNJUNGAN RUMAH (HOME VISIT)';
      introText =
          'Dengan hormat, dalam rangka pembinaan dan sinergi antara pihak sekolah dengan keluarga, kami menyampaikan rencana kunjungan rumah (Home Visit) bagi peserta didik berikut:';
    } else {
      docTitle = 'SURAT PERINGATAN ($warningLevel)';
      introText =
          'Berdasarkan catatan kedisiplinan dan tata tertib sekolah, dengan ini pihak sekolah menerbitkan Surat Peringatan ($warningLevel) kepada peserta didik berikut:';
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (ctx) => [
          _pdfKopSekolah(school, docTitle, letterNo),
          pw.Text(
            'Kepada Yth. Bapak/Ibu ${cleanStr(letter['parent_name'], 'Orang Tua / Wali Murid')}',
            style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
          ),
          if (cleanStr(letter['parent_address']).isNotEmpty)
            pw.Text('di ${cleanStr(letter['parent_address'])}', style: const pw.TextStyle(fontSize: 9.5)),
          pw.SizedBox(height: 10),
          pw.Text(introText, style: const pw.TextStyle(fontSize: 9.5, lineSpacing: 2.5)),
          pw.SizedBox(height: 8),
          _pdfInfoRow('Nama Peserta Didik', cleanStr(letter['student_name'], '-')),
          _pdfInfoRow('NIS / Kelas', '${cleanStr(letter['student_nis'], '-')} / ${cleanStr(letter['class_name'], '-')}'),
          if (letterType == 'warning') _pdfInfoRow('Tingkat Peringatan', warningLevel),
          if (letterType == 'parent_call' || letterType == 'home_visit') ...[
            _pdfInfoRow('Hari / Tanggal Jadwal', formatDateIndo(letter['visit_date']?.toString(), longMonth: true)),
            _pdfInfoRow('Waktu', cleanStr(letter['visit_time'], '-')),
            _pdfInfoRow(
              letterType == 'parent_call' ? 'Tempat Pertemuan' : 'Petugas Kunjungan',
              cleanStr(letter['officers'], '-'),
            ),
          ],
          pw.SizedBox(height: 10),
          _pdfBoxSection('Latar Belakang / Alasan Penerbitan Surat', cleanStr(letter['reasons'])),
          if (violations.isNotEmpty) ...[
            pw.Text(
              'Catatan Pelanggaran Terlampir:',
              style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            ...violations.asMap().entries.map((entry) {
              final v = entry.value is Map ? entry.value as Map : {};
              return pw.Padding(
                padding: const pw.EdgeInsets.only(left: 8, bottom: 3),
                child: pw.Text(
                  '${entry.key + 1}. [${formatDateIndo(v['date']?.toString())}] ${v['title'] ?? '-'} — ${v['description'] ?? ''}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              );
            }),
            pw.SizedBox(height: 8),
          ],
          if (cleanStr(letter['action_plan']).isNotEmpty)
            _pdfBoxSection('Rencana Pembinaan / Tindak Lanjut', cleanStr(letter['action_plan'])),
          if (cleanStr(letter['notes']).isNotEmpty)
            _pdfBoxSection('Catatan Tambahan', cleanStr(letter['notes'])),
          pw.SizedBox(height: 8),
          pw.Text(
            'Demikian surat ini disampaikan untuk menjadi perhatian dan kerja sama yang baik demi perkembangan peserta didik.',
            style: const pw.TextStyle(fontSize: 9.5),
          ),
          pw.SizedBox(height: 22),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.Text('Mengetahui,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.Text('Kepala Sekolah,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 40),
                  pw.Text(
                    headmaster,
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
              pw.Column(
                children: [
                  pw.Text('$city, $dateIndo', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.Text('Guru Bimbingan & Konseling,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 40),
                  pw.Text(
                    cleanStr(letter['counselor_name'], 'Guru BK'),
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final safeName = letterNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return PdfDownloadHelper.saveOrSharePdf(
      bytes: bytes,
      fileName: 'Surat_BK_$safeName.pdf',
      documentLabel: 'Surat Resmi BK',
    );
  }

  static Future<String> exportCareerGuidancePdf(
    Map<String, dynamic> item,
    Map<String, dynamic> school,
  ) async {
    final pdf = pw.Document();
    final code = cleanStr(item['career_code'], 'KR-BK');
    final city = cleanStr(school['city'] ?? school['district'], 'Tempat');
    final dateIndo = formatDateIndo(item['assessment_date']?.toString(), longMonth: true);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (ctx) => [
          _pdfKopSekolah(school, 'LEMBAR PEMETAAN MINAT BAKAT & BIMBINGAN KARIR', code),
          _pdfInfoRow('Nama Peserta Didik', cleanStr(item['student_name'], '-')),
          _pdfInfoRow('NIS / Kelas', '${cleanStr(item['student_nis'], '-')} / ${cleanStr(item['class_name'], '-')}'),
          _pdfInfoRow('Tanggal Pemetaan', dateIndo),
          _pdfInfoRow('Jalur Karir Pilihan', cleanStr(item['career_pathway'], '-')),
          _pdfInfoRow('Instansi / Kampus Tujuan', cleanStr(item['target_institution'], '-')),
          _pdfInfoRow('Prodi / Profesi Impian', cleanStr(item['target_major_or_job'], '-')),
          _pdfInfoRow('Status Asesmen', item['has_assessment'] == true ? 'Sudah Mengikuti Asesmen' : 'Belum Asesmen'),
          _pdfInfoRow('Dukungan Orang Tua', cleanStr(item['parent_support'], '-')),
          _pdfInfoRow('Status Pendampingan', cleanStr(item['status'], '-')),
          pw.SizedBox(height: 10),
          _pdfBoxSection('1. Minat & Bakat Utama', cleanStr(item['interests_talents'])),
          _pdfBoxSection('2. Hasil Asesmen / Psikotes / RIASEC', cleanStr(item['riasec_or_psychotest'])),
          _pdfBoxSection('3. Keunggulan Akademik & Prestasi Pendukung', cleanStr(item['academic_strengths'])),
          _pdfBoxSection('4. Catatan Konsultasi & Analisis Guru BK', cleanStr(item['counseling_notes'])),
          _pdfBoxSection('5. Rencana Persiapan & Tindak Lanjut', cleanStr(item['action_plan'])),
          pw.SizedBox(height: 18),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.Text('Peserta Didik,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 44),
                  pw.Text(
                    cleanStr(item['student_name'], '............................'),
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
              pw.Column(
                children: [
                  pw.Text('$city, $dateIndo', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.Text('Guru Bimbingan & Konseling,', style: const pw.TextStyle(fontSize: 9.5)),
                  pw.SizedBox(height: 36),
                  pw.Text(
                    cleanStr(item['counselor_name'], 'Guru BK'),
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final safeName = code.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return PdfDownloadHelper.saveOrSharePdf(
      bytes: bytes,
      fileName: 'Pemetaan_Karir_$safeName.pdf',
      documentLabel: 'Lembar Pemetaan Karir',
    );
  }
}

class BkKpiGrid2x2 extends StatelessWidget {
  final List<Widget> children;

  const BkKpiGrid2x2({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (int i = 0; i < children.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 10));
      rows.add(
        Row(
          children: [
            Expanded(child: children[i]),
            const SizedBox(width: 10),
            Expanded(
              child: i + 1 < children.length
                  ? children[i + 1]
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

class BkStatCard extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;
  final String? subtitle;
  final IconData icon;
  final Color color;
  final Color? bgColor;

  const BkStatCard({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.subtitle,
    required this.icon,
    required this.color,
    this.bgColor,
  });

  @override
  Widget build(BuildContext context) {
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.4,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: bgColor ?? color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 15, color: color),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              if (unit != null && unit!.isNotEmpty) ...[
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    unit!,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            subtitle ?? '',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10,
              color: AppColors.textMuted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class BkStudentAvatar extends StatelessWidget {
  final String? photo;
  final String name;
  final double size;
  final Color accentColor;

  const BkStudentAvatar({
    super.key,
    this.photo,
    required this.name,
    this.size = 42,
    this.accentColor = const Color(0xFF0D9488),
  });

  @override
  Widget build(BuildContext context) {
    final url = ApiEndpoints.resolveMediaUrl(photo);
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'S';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: (url.isNotEmpty && !url.startsWith('data:image'))
          ? Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Center(
                child: Text(
                  initial,
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.bold,
                    fontSize: size * 0.4,
                    color: accentColor,
                  ),
                ),
              ),
            )
          : Center(
              child: Text(
                initial,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.bold,
                  fontSize: size * 0.4,
                  color: accentColor,
                ),
              ),
            ),
    );
  }
}

class BkBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const BkBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class BkEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final String? actionLabel;
  final VoidCallback? onAction;

  const BkEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.color = const Color(0xFF1B3B6F),
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, size: 28, color: color),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.bold,
              fontSize: 14.5,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppColors.textSecondary,
              height: 1.45,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: onAction,
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: Text(
                actionLabel!,
                style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dialog pemilih siswa terpusat dengan pencarian (Nama / NIS / Kelas)
Future<BkStudentOption?> showBkStudentPickerDialog(
  BuildContext context, {
  required List<BkStudentOption> students,
  int? selectedStudentId,
  String title = 'Pilih Peserta Didik',
}) {
  return showDialog<BkStudentOption>(
    context: context,
    builder: (ctx) {
      String query = '';
      return StatefulBuilder(
        builder: (context, setModalState) {
          final filtered = students.where((s) {
            if (query.trim().isEmpty) return true;
            final q = query.toLowerCase().trim();
            return s.name.toLowerCase().contains(q) ||
                s.nis.toLowerCase().contains(q) ||
                s.className.toLowerCase().contains(q);
          }).toList();

          return Dialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 540, maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.person_search_rounded, color: Color(0xFF1B3B6F), size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      autofocus: true,
                      onChanged: (v) => setModalState(() => query = v),
                      decoration: InputDecoration(
                        hintText: 'Cari nama siswa, NIS, atau kelas...',
                        hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textMuted),
                        prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Color(0xFF1B3B6F)),
                        filled: true,
                        fillColor: AppColors.background,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                'Siswa tidak ditemukan.',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final st = filtered[i];
                              final isSel = st.id == selectedStudentId;
                              return InkWell(
                                onTap: () => Navigator.pop(ctx, st),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? const Color(0xFF1B3B6F).withValues(alpha: 0.08)
                                        : AppColors.background,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isSel ? const Color(0xFF1B3B6F) : AppColors.border,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      BkStudentAvatar(photo: st.photo, name: st.name, size: 36, accentColor: const Color(0xFF1B3B6F)),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              st.name,
                                              style: GoogleFonts.plusJakartaSans(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13,
                                                color: AppColors.textPrimary,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              'NIS: ${st.nis} • Kelas ${st.className}',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (isSel)
                                        const Icon(Icons.check_circle_rounded, color: Color(0xFF1B3B6F), size: 18),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<bool> showBkConfirmDeleteDialog(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(title, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15.5)),
      content: Text(message, style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.danger,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Ya, Hapus', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
  return res == true;
}

Widget bkDetailRow(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
          ),
        ),
        const Text(': ', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        Expanded(
          child: Text(
            value.trim().isEmpty ? '-' : value,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}

InputDecoration bkInputDecoration(String label, {String? hint, IconData? prefixIcon}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: AppColors.textSecondary),
    hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted),
    prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 18, color: AppColors.textSecondary) : null,
    filled: true,
    fillColor: AppColors.background,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFF1B3B6F), width: 1.5),
    ),
  );
}
