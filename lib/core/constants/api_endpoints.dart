import 'package:flutter/foundation.dart';

class ApiEndpoints {
  /// URL API produksi yang ditanam saat build rilis via:
  /// flutter build apk --release --dart-define=API_URL=https://api.sekolah.sch.id --dart-define=CBT_API_URL=https://apicbt.sekolah.sch.id
  static const String _envApiUrl = String.fromEnvironment('API_URL', defaultValue: '');
  static const String _envCbtApiUrl = String.fromEnvironment('CBT_API_URL', defaultValue: '');

  /// Form pengaturan URL API hanya ditampilkan di mode debug/profile, otomatis hilang di build release (.apk/.ipa).
  static const bool allowManualServerConfig = !kReleaseMode;

  static String _initialUrl(String envUrl, String devFallback) {
    final cleaned = _normalizeUrl(envUrl);
    return cleaned.isNotEmpty ? cleaned : devFallback;
  }

  // IP lokal Wi-Fi komputer saat ini: 192.168.100.18 (fallback development)
  // Port FastAPI NextSiak: 5000 | Port Microservice CBT Mandiri: 5005
  static String baseUrl = _initialUrl(
    _envApiUrl,
    kIsWeb ? "http://localhost:5000" : "http://192.168.100.18:5000",
  );
  static String cbtBaseUrl = _initialUrl(
    _envCbtApiUrl,
    kIsWeb ? "http://localhost:5005" : "http://192.168.100.18:5005",
  );
  static bool _hasCustomCbtBaseUrl = _envCbtApiUrl.trim().isNotEmpty;

  static String _normalizeUrl(String url) {
    var cleaned = url.trim();
    if (cleaned.isEmpty) return '';
    if (!cleaned.startsWith('http://') && !cleaned.startsWith('https://')) {
      cleaned = 'http://$cleaned';
    }
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  static void setBaseUrl(String url) {
    final cleaned = _normalizeUrl(url);
    if (cleaned.isEmpty) return;
    baseUrl = cleaned;
    // Jika admin/siswa belum mengatur URL CBT secara terpisah, otomatis turunkan host yang sama di port 5005
    if (!_hasCustomCbtBaseUrl) {
      final uri = Uri.tryParse(cleaned);
      if (uri != null && uri.host.isNotEmpty) {
        cbtBaseUrl = '${uri.scheme}://${uri.host}:5005';
      }
    }
  }

  static void setCbtBaseUrl(String url, {bool markCustom = true}) {
    final cleaned = _normalizeUrl(url);
    if (cleaned.isEmpty) return;
    cbtBaseUrl = cleaned;
    if (markCustom) _hasCustomCbtBaseUrl = true;
  }

  /// Menormalisasi URL gambar/audio soal dari server CBT (Port 5005)
  static String resolveCbtMediaUrl(String? url) {
    if (url == null) return '';
    final trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('data:image')) return trimmed;
    if (trimmed.startsWith('http://localhost:5005') ||
        trimmed.startsWith('http://127.0.0.1:5005')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) return '$cbtBaseUrl${uri.path}';
    }
    if (trimmed.startsWith('/api/cbt-backend/')) {
      return '$cbtBaseUrl/${trimmed.substring('/api/cbt-backend/'.length)}';
    }
    if (trimmed.startsWith('/uploads/')) {
      return '$cbtBaseUrl/static$trimmed';
    }
    if (trimmed.startsWith('/')) {
      return '$cbtBaseUrl$trimmed';
    }
    return trimmed;
  }

  /// Menormalisasi URL foto / tanda tangan dari backend agar selalu dapat diakses di HP/Web
  static String resolveMediaUrl(String? url) {
    if (url == null) return '';
    final trimmed = url.trim();
    if (trimmed.isEmpty ||
        trimmed == '/avatar.png' ||
        trimmed == '/placeholder-image.png') {
      return '';
    }
    if (trimmed.startsWith('data:image')) {
      return trimmed;
    }
    if (trimmed.startsWith('http://localhost:5000') ||
        trimmed.startsWith('http://127.0.0.1:5000')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        return '$baseUrl${uri.path}';
      }
    }
    if (trimmed.startsWith('/uploads/')) {
      return '$baseUrl/static$trimmed';
    }
    if (trimmed.startsWith('/')) {
      return '$baseUrl$trimmed';
    }
    return trimmed;
  }

  // Auth
  static String get login => "$baseUrl/api/auth/login";
  static String get me => "$baseUrl/api/auth/me";

  // Siswa
  static String get studentProfile => "$baseUrl/api/students/profile";
  static String get studentSchedule => "$baseUrl/api/students/schedule";
  static String get studentAttendance => "$baseUrl/api/students/attendance";
  static String get studentGrades => "$baseUrl/api/students/grades";
  static String get studentFinance => "$baseUrl/api/keuangan/student-bills";
  static String get studentLibrary => "$baseUrl/api/perpustakaan/my-books";
  static String get studentPkl => "$baseUrl/api/pkl/my-status";
  static String get studentPklLogbook => "$baseUrl/api/pkl/logbook";

  // Guru
  static String get teacherProfile => "$baseUrl/api/teachers/profile";
  static String get teacherSchedule => "$baseUrl/api/teachers/schedule";
  static String get teacherClasses => "$baseUrl/api/teachers/classes";
  static String get teacherAttendanceSubmit => "$baseUrl/api/attendance/submit";
  static String get teacherGradesSubmit => "$baseUrl/api/grades/submit";
  static String get teacherPklStudents => "$baseUrl/api/pkl/mentored-students";
  static String get teacherPklValidation => "$baseUrl/api/pkl/validate-logbook";

  // Endpoints Riil Backend NextSiak (Sinkron dengan Web)
  static String teacherDashboardStats(String teacherId, {String? academicYearId}) {
    if (academicYearId != null && academicYearId.isNotEmpty) {
      return "$baseUrl/api/teacher/dashboard-stats?teacher_id=$teacherId&academic_year_id=$academicYearId";
    }
    return "$baseUrl/api/teacher/dashboard-stats?teacher_id=$teacherId";
  }

  static String get teachersList => "$baseUrl/list/teachers";
  static String teacherDetailByUuid(String uuid) => "$baseUrl/list/teachers/$uuid";
  static String teacherUpdate(String numericId) => "$baseUrl/list/teachers/$numericId";
  static String teacherHomeroomStatus(String teacherId) => "$baseUrl/api/teacher/homeroom-status?teacher_id=$teacherId";
  static String get uploadFile => "$baseUrl/api/upload";

  static String teacherHomeroomDetails(String teacherId, {int? classId, String? academicYearId}) {
    final params = <String>[];
    params.add("teacher_id=$teacherId");
    if (classId != null) params.add("class_id=$classId");
    if (academicYearId != null && academicYearId.isNotEmpty) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/teacher/homeroom-details?${params.join('&')}";
  }

  static String get teacherHomeroomAttendanceSave => "$baseUrl/api/teacher/homeroom-attendance";
  static String get teacherHomeroomNotesSubmit => "$baseUrl/api/teacher/homeroom-notes";
  static String teacherHomeroomNoteDelete(int noteId) => "$baseUrl/api/teacher/homeroom-notes/$noteId";

  static String teacherHomeroomFinance(String teacherId, {int? classId, int? academicYearId}) {
    final params = <String>["teacher_id=$teacherId"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (classId != null) params.add("class_id=$classId");
    return "$baseUrl/api/teacher/homeroom-finance?${params.join('&')}";
  }

  static String studentSppCard(int studentId, {int? academicYearId}) {
    if (academicYearId != null) {
      return "$baseUrl/api/keuangan/tagihan/siswa/$studentId?academic_year_id=$academicYearId";
    }
    return "$baseUrl/api/keuangan/tagihan/siswa/$studentId";
  }

  static String teacherLessons(String teacherId, {String? academicYearId}) {
    if (academicYearId != null && academicYearId.isNotEmpty) {
      return "$baseUrl/list/lessons?teacher_id=$teacherId&academic_year_id=$academicYearId";
    }
    return "$baseUrl/list/lessons?teacher_id=$teacherId";
  }

  static String teacherJournals(String teacherId) => "$baseUrl/api/teacher/journals?teacher_id=$teacherId";
  static String get teacherJournalsSubmit => "$baseUrl/api/teacher/journals";
  static String teacherJournalDelete(int journalId) => "$baseUrl/api/teacher/journals/$journalId";

  static String get activeAcademicYear => "$baseUrl/api/academic-years/active";

  static String teacherJournalTodayStatus(String teacherId, {int? academicYearId}) {
    final params = <String>["teacher_id=$teacherId"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/teacher/journals/today-status?${params.join('&')}";
  }

  static String teacherJournalPerformance(String teacherId, {int? academicYearId}) {
    final params = <String>["teacher_id=$teacherId"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/teacher/journals/performance?${params.join('&')}";
  }

  static String teacherJournalMonthlyTable(
    String teacherId, {
    required int month,
    required int year,
    int? academicYearId,
    String? classId,
  }) {
    final params = <String>[
      "teacher_id=$teacherId",
      "month=$month",
      "year=$year",
    ];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (classId != null && classId.isNotEmpty && classId != 'all') params.add("class_id=$classId");
    return "$baseUrl/api/teacher/journals/monthly-table?${params.join('&')}";
  }

  static String teacherJournalMonthlyStats(
    String teacherId, {
    required int month,
    required int year,
    int? academicYearId,
    String? classId,
  }) {
    final params = <String>[
      "teacher_id=$teacherId",
      "month=$month",
      "year=$year",
    ];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (classId != null && classId.isNotEmpty && classId != 'all') params.add("class_id=$classId");
    return "$baseUrl/api/teacher/journals/monthly-stats?${params.join('&')}";
  }

  static String classStudents(int classId, {int? academicYearId, String? date}) {
    final params = <String>["class_id=$classId"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (date != null && date.isNotEmpty) params.add("date=$date");
    return "$baseUrl/list/students?${params.join('&')}";
  }

  // Guru Wali & Ekstrakurikuler & Akun
  static String teacherGuardianStudents(String teacherId, {int? academicYearId}) {
    if (academicYearId != null) {
      return "$baseUrl/api/guardian/my-students?teacher_id=$teacherId&academic_year_id=$academicYearId";
    }
    return "$baseUrl/api/guardian/my-students?teacher_id=$teacherId";
  }

  static String teacherGuardianLogs(String teacherId, {int? academicYearId}) {
    if (academicYearId != null) {
      return "$baseUrl/api/guardian/guidance-logs?teacher_id=$teacherId&academic_year_id=$academicYearId";
    }
    return "$baseUrl/api/guardian/guidance-logs?teacher_id=$teacherId";
  }

  static String get teacherGuardianLogsSubmit => "$baseUrl/api/guardian/guidance-logs";
  static String teacherGuardianLogDelete(int logId) => "$baseUrl/api/guardian/guidance-logs/$logId";

  static String get allStudentsList => "$baseUrl/list/students";

  static String studentsList({int? academicYearId}) {
    if (academicYearId != null) {
      return "$baseUrl/list/students?academic_year_id=$academicYearId";
    }
    return "$baseUrl/list/students";
  }

  // =========================================================================
  // BIMBINGAN KONSELING (GURU BK) — Sinkron 100% dengan Web NextSiak
  // =========================================================================
  static String counselorStudents(String teacherId, {int? academicYearId, int? classId}) {
    final params = <String>["teacher_id=${Uri.encodeQueryComponent(teacherId)}"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (classId != null) params.add("class_id=$classId");
    return "$baseUrl/api/counselor/students?${params.join('&')}";
  }

  static String counselorAttendanceSummary(String teacherId, {int? academicYearId, int? classId}) {
    final params = <String>["teacher_id=${Uri.encodeQueryComponent(teacherId)}"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (classId != null) params.add("class_id=$classId");
    return "$baseUrl/api/counselor/attendance-summary?${params.join('&')}";
  }

  static String counselorStudentAttendanceDetail(int studentId, {int? academicYearId}) {
    final params = <String>["student_id=$studentId"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/counselor/student-attendance-detail?${params.join('&')}";
  }

  static String counselingClassesStudents({String? teacherId, int? academicYearId, bool includeAll = false}) {
    final params = <String>[];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (includeAll) params.add("include_all=true");
    if (params.isEmpty) return "$baseUrl/api/counseling/classes/students";
    return "$baseUrl/api/counseling/classes/students?${params.join('&')}";
  }

  static String counselingViolations({int? academicYearId}) {
    if (academicYearId != null) {
      return "$baseUrl/api/counseling/violations?academic_year_id=$academicYearId";
    }
    return "$baseUrl/api/counseling/violations";
  }

  static String get counselingViolationsSubmit => "$baseUrl/api/counseling/violations";
  static String counselingViolationById(int id) => "$baseUrl/api/counseling/violations/$id";

  static String get counselingViolationTypes => "$baseUrl/api/counseling/violation-types";
  static String counselingViolationTypeById(int id) => "$baseUrl/api/counseling/violation-types/$id";
  static String counselingPointsRecap({int? academicYearId}) {
    if (academicYearId != null) {
      return "$baseUrl/api/counseling/violations/points-recap?academic_year_id=$academicYearId";
    }
    return "$baseUrl/api/counseling/violations/points-recap";
  }

  static String counselingTeacherReports({
    String? teacherId,
    int? academicYearId,
    String? classId,
    String? status,
    String? search,
  }) {
    final params = <String>[];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (classId != null && classId.isNotEmpty && classId != 'all') {
      params.add("class_id=${Uri.encodeQueryComponent(classId)}");
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      params.add("status=${Uri.encodeQueryComponent(status)}");
    }
    if (search != null && search.trim().isNotEmpty) {
      params.add("search=${Uri.encodeQueryComponent(search.trim())}");
    }
    if (params.isEmpty) return "$baseUrl/api/counseling/teacher-reports";
    return "$baseUrl/api/counseling/teacher-reports?${params.join('&')}";
  }

  static String counselingTeacherReportFollowUp(int noteId) =>
      "$baseUrl/api/counseling/teacher-reports/$noteId/follow-up";

  static String counselingRecords({
    String? teacherId,
    int? academicYearId,
    String? category,
    String? status,
    String? classId,
    String? search,
  }) {
    final params = <String>[];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (category != null && category.isNotEmpty && category != 'all') {
      params.add("category=${Uri.encodeQueryComponent(category)}");
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      params.add("status=${Uri.encodeQueryComponent(status)}");
    }
    if (classId != null && classId.isNotEmpty && classId != 'all') {
      params.add("class_id=${Uri.encodeQueryComponent(classId)}");
    }
    if (search != null && search.trim().isNotEmpty) {
      params.add("search=${Uri.encodeQueryComponent(search.trim())}");
    }
    if (params.isEmpty) return "$baseUrl/api/counseling/records";
    return "$baseUrl/api/counseling/records?${params.join('&')}";
  }

  static String get counselingRecordsSubmit => "$baseUrl/api/counseling/records";
  static String counselingRecordById(int id) => "$baseUrl/api/counseling/records/$id";

  static String counselingHomeVisits({
    String? teacherId,
    int? academicYearId,
    String? category,
    String? status,
    String? classId,
    String? search,
  }) {
    final params = <String>[];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (category != null && category.isNotEmpty && category != 'all') {
      params.add("category=${Uri.encodeQueryComponent(category)}");
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      params.add("status=${Uri.encodeQueryComponent(status)}");
    }
    if (classId != null && classId.isNotEmpty && classId != 'all') {
      params.add("class_id=${Uri.encodeQueryComponent(classId)}");
    }
    if (search != null && search.trim().isNotEmpty) {
      params.add("search=${Uri.encodeQueryComponent(search.trim())}");
    }
    if (params.isEmpty) return "$baseUrl/api/counseling/home-visits";
    return "$baseUrl/api/counseling/home-visits?${params.join('&')}";
  }

  static String get counselingHomeVisitsSubmit => "$baseUrl/api/counseling/home-visits";
  static String counselingHomeVisitById(int id) => "$baseUrl/api/counseling/home-visits/$id";

  static String counselingLetters({
    String? teacherId,
    int? academicYearId,
    String? letterType,
    String? classId,
    String? search,
  }) {
    final params = <String>[];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (letterType != null && letterType.isNotEmpty && letterType != 'all') {
      params.add("letter_type=${Uri.encodeQueryComponent(letterType)}");
    }
    if (classId != null && classId.isNotEmpty && classId != 'all') {
      params.add("class_id=${Uri.encodeQueryComponent(classId)}");
    }
    if (search != null && search.trim().isNotEmpty) {
      params.add("search=${Uri.encodeQueryComponent(search.trim())}");
    }
    if (params.isEmpty) return "$baseUrl/api/counseling/letters";
    return "$baseUrl/api/counseling/letters?${params.join('&')}";
  }

  static String get counselingLettersSubmit => "$baseUrl/api/counseling/letters";
  static String counselingLetterById(int id) => "$baseUrl/api/counseling/letters/$id";
  static String counselingLetterStudentSummary(int studentId) =>
      "$baseUrl/api/counseling/letters/student-summary/$studentId";

  static String counselingCareer({
    String? teacherId,
    int? academicYearId,
    String? pathway,
    String? status,
    String? assessment,
    String? classId,
    String? search,
  }) {
    final params = <String>[];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    if (pathway != null && pathway.isNotEmpty && pathway != 'all') {
      params.add("pathway=${Uri.encodeQueryComponent(pathway)}");
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      params.add("status=${Uri.encodeQueryComponent(status)}");
    }
    if (assessment != null && assessment.isNotEmpty && assessment != 'all') {
      params.add("assessment=${Uri.encodeQueryComponent(assessment)}");
    }
    if (classId != null && classId.isNotEmpty && classId != 'all') {
      params.add("class_id=${Uri.encodeQueryComponent(classId)}");
    }
    if (search != null && search.trim().isNotEmpty) {
      params.add("search=${Uri.encodeQueryComponent(search.trim())}");
    }
    if (params.isEmpty) return "$baseUrl/api/counseling/career";
    return "$baseUrl/api/counseling/career?${params.join('&')}";
  }

  static String get counselingCareerSubmit => "$baseUrl/api/counseling/career";
  static String counselingCareerById(int id) => "$baseUrl/api/counseling/career/$id";

  static String teacherExtracurriculars(String teacherId) => "$baseUrl/api/teacher/extracurriculars?teacher_id=$teacherId";
  static String teacherExtracurricularStatus(String teacherId) => "$baseUrl/api/teacher/extracurricular-status?teacher_id=$teacherId";
  static String extraDetail(int extraId) => "$baseUrl/api/extracurriculars/$extraId";
  static String extraMembers(int extraId) => "$baseUrl/api/extracurriculars/$extraId/members";
  static String extraMemberStatus(int extraId, int memberId) => "$baseUrl/api/extracurriculars/$extraId/members/$memberId";
  static String extraPrograms(int extraId) => "$baseUrl/api/extracurriculars/$extraId/programs";
  static String extraProgramsSubmit(int extraId) => "$baseUrl/api/extracurriculars/$extraId/programs";
  static String extraProgramById(int extraId, int programId) => "$baseUrl/api/extracurriculars/$extraId/programs/$programId";
  static String extraActivities(int extraId) => "$baseUrl/api/extracurriculars/$extraId/activities";
  static String extraActivitiesSubmit(int extraId) => "$baseUrl/api/extracurriculars/$extraId/activities";
  static String extraActivityById(int extraId, int activityId) => "$baseUrl/api/extracurriculars/$extraId/activities/$activityId";
  static String extraActivityPhoto(int extraId, int activityId) => "$baseUrl/api/extracurriculars/$extraId/activities/$activityId/photo";
  static String extraActivityAttendance(int extraId, int activityId) => "$baseUrl/api/extracurriculars/$extraId/activities/$activityId/attendance";
  static String extraAttendanceRecap(int extraId) => "$baseUrl/api/extracurriculars/$extraId/attendance-recap";

  static String get teacherChangePassword => "$baseUrl/api/teacher/change-password";

  // Sistem, Geotagging & Profil Sekolah (untuk Watermark Jurnal KBM)
  static String reverseGeocode(double lat, double lng) =>
      "$baseUrl/api/system/reverse-geocode?lat=$lat&lng=$lng";
  static String staticMap(double lat, double lng, {int w = 240, int h = 160}) =>
      "$baseUrl/api/system/static-map?lat=$lat&lng=$lng&w=$w&h=$h";
  static String get schoolProfile => "$baseUrl/api/school-profile";
  static String get systemSettings => "$baseUrl/api/system-settings";

  // Ekosistem Aplikasi Sekolah (AppSwitcher - Sinkron dengan Web NextSiak)
  static String ecosystemApps({String? role, String? userId, String? nip, String? nisn}) {
    final params = <String>[];
    if (role != null && role.isNotEmpty) {
      params.add("role=${Uri.encodeQueryComponent(role)}");
    }
    if (userId != null && userId.isNotEmpty) {
      params.add("user_id=${Uri.encodeQueryComponent(userId)}");
    }
    if (nip != null && nip.isNotEmpty) {
      params.add("nip=${Uri.encodeQueryComponent(nip)}");
    }
    if (nisn != null && nisn.isNotEmpty) {
      params.add("nisn=${Uri.encodeQueryComponent(nisn)}");
    }
    if (params.isEmpty) return "$baseUrl/api/ecosystem/apps";
    return "$baseUrl/api/ecosystem/apps?${params.join('&')}";
  }

  // Endpoints Riil Portal Siswa (Sinkron 100% dengan Web NextSiak, Sipanda & Pustaloka)
  static String studentDashboardStats(String studentId, {int? academicYearId}) {
    final params = <String>["student_id=${Uri.encodeQueryComponent(studentId)}"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/student/dashboard-stats?${params.join('&')}";
  }

  static String studentProfileDetail(String studentId, {int? academicYearId}) {
    final params = <String>["student_id=${Uri.encodeQueryComponent(studentId)}"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/student/profile?${params.join('&')}";
  }

  static String studentCardTemplate(String orientation) =>
      "$baseUrl/api/student-card/template?orientation=${Uri.encodeQueryComponent(orientation)}";

  static String get studentProfileUpdate => "$baseUrl/api/student/profile";
  static String studentFamilyList(String studentId) =>
      "$baseUrl/api/student/family?student_id=${Uri.encodeQueryComponent(studentId)}";
  static String get studentFamilyCreate => "$baseUrl/api/student/family";
  static String studentFamilyById(int id) => "$baseUrl/api/student/family/$id";

  static String studentScheduleDetail(String studentId, {int? academicYearId}) {
    final params = <String>["student_id=${Uri.encodeQueryComponent(studentId)}"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/student/schedule?${params.join('&')}";
  }

  static String studentBehaviorNotes(
    String studentId, {
    required String type, // 'achievements' | 'discipline'
    int? academicYearId,
  }) {
    final params = <String>[
      "student_id=${Uri.encodeQueryComponent(studentId)}",
      "type=${Uri.encodeQueryComponent(type)}",
    ];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/student/behavior-notes?${params.join('&')}";
  }

  static String studentExtracurriculars(String studentId) =>
      "$baseUrl/api/student/extracurriculars?student_id=${Uri.encodeQueryComponent(studentId)}";
  static String get studentExtracurricularApply => "$baseUrl/api/student/extracurriculars/apply";
  static String get studentExtracurricularCancel => "$baseUrl/api/student/extracurriculars/cancel";

  static String studentExtracurricularAttendance(String studentId, {int? academicYearId}) {
    final params = <String>["student_id=${Uri.encodeQueryComponent(studentId)}"];
    if (academicYearId != null) params.add("academic_year_id=$academicYearId");
    return "$baseUrl/api/student/extracurricular-attendance?${params.join('&')}";
  }

  static String studentSklView(String studentId) =>
      "$baseUrl/api/skl/student-view?student_id=${Uri.encodeQueryComponent(studentId)}";
  static String get studentSklTrackDownload => "$baseUrl/api/skl/track-download";
  static String studentTracerMe(String studentId) =>
      "$baseUrl/api/alumni/tracer/me?student_id=${Uri.encodeQueryComponent(studentId)}";
  static String get studentTracerSubmit => "$baseUrl/api/alumni/tracer";
  static String get studentChangePassword => "$baseUrl/api/student/change-password";
  static String studentCareer({int? studentId}) =>
      studentId != null ? "$baseUrl/api/student/career?student_id=$studentId" : "$baseUrl/api/student/career";

  // Sipanda (Portal Keuangan Siswa)
  static String studentFinanceTagihan(String studentId, {int? academicYearId}) {
    final base = "$baseUrl/api/keuangan/portal-siswa/tagihan/${Uri.encodeComponent(studentId)}";
    if (academicYearId != null) return "$base?academic_year_id=$academicYearId";
    return base;
  }

  static String studentFinanceRiwayat(String studentId) =>
      "$baseUrl/api/keuangan/portal-siswa/riwayat/${Uri.encodeComponent(studentId)}";
  static String studentFinanceKwitansi(String noTransaksi) =>
      "$baseUrl/api/keuangan/transaksi/kwitansi/${Uri.encodeComponent(noTransaksi)}";
  static String studentFinanceKwitansiNonSpp(String noTransaksi) =>
      "$baseUrl/api/keuangan/transaksi-non-spp/kwitansi/${Uri.encodeComponent(noTransaksi)}";
  static String get studentFinanceKonfirmasiTransfer =>
      "$baseUrl/api/keuangan/portal-siswa/konfirmasi-transfer";

  // Perpustakaan (Pustaloka - Portal Guru, Portal Siswa & OPAC)
  static String libraryTeacherDashboard({String? teacherId, String? identifier}) {
    final params = <String>[];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (identifier != null && identifier.isNotEmpty) {
      params.add("identifier=${Uri.encodeQueryComponent(identifier)}");
    }
    if (params.isEmpty) return "$baseUrl/api/library/student/dashboard";
    return "$baseUrl/api/library/student/dashboard?${params.join('&')}";
  }

  static String libraryStudentDashboard({String? studentId, String? identifier}) {
    final params = <String>[];
    if (studentId != null && studentId.isNotEmpty) {
      params.add("student_id=${Uri.encodeQueryComponent(studentId)}");
    }
    if (identifier != null && identifier.isNotEmpty) {
      params.add("identifier=${Uri.encodeQueryComponent(identifier)}");
    }
    if (params.isEmpty) return "$baseUrl/api/library/student/dashboard";
    return "$baseUrl/api/library/student/dashboard?${params.join('&')}";
  }

  static String libraryStudentClearance(String studentId) =>
      "$baseUrl/api/library/student/${Uri.encodeComponent(studentId)}/clearance?type=student";

  static String get libraryCategories => "$baseUrl/api/library/categories";

  static String libraryBooks({
    String? search,
    int? categoryId,
    String? type,
    String? availability,
    String sortBy = 'newest',
    int page = 1,
    int limit = 24,
  }) {
    final params = <String>[
      "sort_by=${Uri.encodeQueryComponent(sortBy)}",
      "page=$page",
      "limit=$limit",
    ];
    if (search != null && search.trim().isNotEmpty) {
      params.add("search=${Uri.encodeQueryComponent(search.trim())}");
    }
    if (categoryId != null) {
      params.add("category_id=$categoryId");
    }
    if (type != null && type.isNotEmpty && type != 'all') {
      params.add("type=${Uri.encodeQueryComponent(type)}");
    }
    if (availability != null && availability.isNotEmpty && availability != 'all') {
      params.add("availability=${Uri.encodeQueryComponent(availability)}");
    }
    return "$baseUrl/api/library/books?${params.join('&')}";
  }

  static String libraryBookDetail(int bookId) => "$baseUrl/api/library/books/$bookId";

  static String libraryLoans({
    String status = 'all',
    String? teacherId,
    String? studentId,
    String? borrowerIdentifier,
    String? search,
    int page = 1,
    int limit = 30,
  }) {
    final params = <String>[
      "status=${Uri.encodeQueryComponent(status)}",
      "page=$page",
      "limit=$limit",
    ];
    if (teacherId != null && teacherId.isNotEmpty) {
      params.add("teacher_id=${Uri.encodeQueryComponent(teacherId)}");
    }
    if (studentId != null && studentId.isNotEmpty) {
      params.add("student_id=${Uri.encodeQueryComponent(studentId)}");
    }
    if (borrowerIdentifier != null && borrowerIdentifier.isNotEmpty) {
      params.add("borrower_identifier=${Uri.encodeQueryComponent(borrowerIdentifier)}");
    }
    if (search != null && search.trim().isNotEmpty) {
      params.add("search=${Uri.encodeQueryComponent(search.trim())}");
    }
    return "$baseUrl/api/library/loans?${params.join('&')}";
  }

  // CBT Mandiri (Microservice Terisolasi Port 5005 — 0% Beban ke Server SIAK saat Ujian)
  static String get cbtHealth => "$cbtBaseUrl/";
  static String get cbtLogin => "$cbtBaseUrl/api/cbt/auth/login";
  static String get cbtSsoExchange => "$cbtBaseUrl/api/cbt/auth/sso-exchange";
  static String get cbtMe => "$cbtBaseUrl/api/cbt/auth/me";
  static String get cbtAvailableExams => "$cbtBaseUrl/api/cbt/student/available-exams";
  static String get cbtExamEvents => "$cbtBaseUrl/api/cbt/student/exam-events";
  static String get cbtExamStateVersion => "$cbtBaseUrl/api/cbt/student/exam-state-version";
  static String get cbtStartExam => "$cbtBaseUrl/api/cbt/student/start-exam";
  static String get cbtSaveAnswer => "$cbtBaseUrl/api/cbt/student/save-answer";
  static String get cbtReportViolation => "$cbtBaseUrl/api/cbt/student/report-violation";
  static String get cbtUnlockWithCode => "$cbtBaseUrl/api/cbt/student/unlock-with-code";
  static String get cbtHeartbeat => "$cbtBaseUrl/api/cbt/student/heartbeat";
  static String get cbtSubmitExam => "$cbtBaseUrl/api/cbt/student/submit-exam";
}
