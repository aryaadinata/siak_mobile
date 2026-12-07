import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import 'teacher_homeroom_screen.dart';
import 'teacher_schedule_screen.dart';
import 'counseling/teacher_counselor_classes_screen.dart';

final _uuidRegex = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

const List<String> _indoMonths = [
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

String _formatDateIndo(String? dateStr) {
  if (dateStr == null || dateStr.trim().isEmpty) return '-';
  try {
    final cleaned = dateStr.trim().length >= 10 ? dateStr.trim().substring(0, 10) : dateStr.trim();
    final parsed = DateTime.tryParse(cleaned);
    if (parsed == null) return dateStr;
    final monthName = (parsed.month >= 1 && parsed.month <= 12) ? _indoMonths[parsed.month] : '${parsed.month}';
    return '${parsed.day} $monthName ${parsed.year}';
  } catch (_) {
    return dateStr;
  }
}

String? _calculateAgeText(String? birthday) {
  if (birthday == null || birthday.trim().isEmpty) return null;
  try {
    final cleaned = birthday.trim().length >= 10 ? birthday.trim().substring(0, 10) : birthday.trim();
    final birthDate = DateTime.tryParse(cleaned);
    if (birthDate == null) return null;
    final today = DateTime.now();
    int age = today.year - birthDate.year;
    if (today.month < birthDate.month || (today.month == birthDate.month && today.day < birthDate.day)) {
      age--;
    }
    return age > 0 ? '$age tahun' : null;
  } catch (_) {
    return null;
  }
}

String _formatTeacherFullName(Map<String, dynamic>? teacher, Map<String, dynamic>? user) {
  if (teacher == null) return user?['name']?.toString() ?? 'Bapak/Ibu Guru';
  final baseName = (teacher['teacher_name'] ?? teacher['name'] ?? user?['name'] ?? '').toString().trim();
  final front = (teacher['front_title'] ?? '').toString().trim();
  final back = (teacher['back_title'] ?? '').toString().trim();
  final buffer = StringBuffer();
  if (front.isNotEmpty) {
    buffer.write('$front ');
  }
  buffer.write(baseName);
  if (back.isNotEmpty) {
    buffer.write(', $back');
  }
  final result = buffer.toString().trim();
  return result.isNotEmpty ? result : (baseName.isNotEmpty ? baseName : 'Bapak/Ibu Guru');
}

/// Widget helper untuk menampilkan foto/tanda tangan baik dari URL server maupun base64 data URI
Widget _buildResolvedImage({
  required String? rawUrl,
  Uint8List? memoryBytes,
  BoxFit fit = BoxFit.cover,
  required Widget fallback,
}) {
  if (memoryBytes != null) {
    return Image.memory(
      memoryBytes,
      fit: fit,
      errorBuilder: (_, __, ___) => fallback,
    );
  }
  final resolved = ApiEndpoints.resolveMediaUrl(rawUrl);
  if (resolved.isEmpty) return fallback;

  if (resolved.startsWith('data:image')) {
    try {
      final commaIdx = resolved.indexOf(',');
      if (commaIdx != -1) {
        final bytes = base64Decode(resolved.substring(commaIdx + 1));
        return Image.memory(
          bytes,
          fit: fit,
          errorBuilder: (_, __, ___) => fallback,
        );
      }
    } catch (_) {
      return fallback;
    }
  }

  return Image.network(
    resolved,
    fit: fit,
    loadingBuilder: (context, child, loadingProgress) {
      if (loadingProgress == null) return child;
      return const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    },
    errorBuilder: (_, __, ___) => fallback,
  );
}

class TeacherProfileScreen extends StatefulWidget {
  const TeacherProfileScreen({super.key});

  @override
  State<TeacherProfileScreen> createState() => _TeacherProfileScreenState();
}

class _TeacherProfileScreenState extends State<TeacherProfileScreen> {
  Map<String, dynamic>? _user;
  Map<String, dynamic>? _teacher;
  Map<String, dynamic>? _homeroom;
  List<dynamic> _lessons = [];
  bool _isLoading = true;
  String? _errorMessage;
  String? _copiedField;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final storedUser = await StorageService.getUser();
      if (mounted) setState(() => _user = storedUser);

      if (storedUser == null || storedUser['id'] == null) {
        if (mounted) {
          setState(() {
            _errorMessage = 'Sesi pengguna tidak ditemukan. Silakan login kembali.';
            _isLoading = false;
          });
        }
        return;
      }

      final numericId = storedUser['id'].toString();
      String teacherUuid = (storedUser['teacher_id'] ?? storedUser['teacher_unique_id'] ?? '').toString().trim();

      // Jika sesi lama belum menyimpan UUID teacher_id, ambil otomatis dari /api/auth/me
      if (!_uuidRegex.hasMatch(teacherUuid)) {
        try {
          final meRes = await ApiService.get(ApiEndpoints.me);
          if (meRes.statusCode == 200) {
            final meData = jsonDecode(meRes.body);
            final meUser = meData['user'] as Map<String, dynamic>?;
            final fetchedUuid = (meUser?['teacher_id'] ?? meUser?['teacher_unique_id'] ?? '').toString().trim();
            if (_uuidRegex.hasMatch(fetchedUuid)) {
              teacherUuid = fetchedUuid;
              final mergedUser = Map<String, dynamic>.from(storedUser);
              mergedUser['teacher_id'] = teacherUuid;
              mergedUser['teacher_unique_id'] = teacherUuid;
              await StorageService.saveUser(mergedUser);
              if (mounted) setState(() => _user = mergedUser);
            }
          }
        } catch (e) {
          debugPrint('Info: gagal mengambil UUID dari /api/auth/me: $e');
        }
      }

      // Ambil 3 sumber data persis seperti Web NextSiak secara paralel:
      // 1. Detail lengkap guru (/list/teachers/{uuid})
      // 2. Status wali kelas (/api/teacher/homeroom-status)
      // 3. Jadwal mengajar & beban JP (/list/lessons)
      final Future<Map<String, dynamic>?> teacherFuture = _fetchFullTeacherDetail(numericId, teacherUuid);
      final Future<Map<String, dynamic>?> homeroomFuture = _fetchHomeroomStatus(numericId);
      final Future<List<dynamic>> lessonsFuture = _fetchLessons(numericId);

      final results = await Future.wait([teacherFuture, homeroomFuture, lessonsFuture]);

      final teacherData = results[0] as Map<String, dynamic>?;
      final homeroomData = results[1] as Map<String, dynamic>?;
      final lessonsData = results[2] as List<dynamic>;

      if (mounted) {
        setState(() {
          _teacher = teacherData;
          _homeroom = homeroomData;
          _lessons = lessonsData;
          if (teacherData == null) {
            _errorMessage = 'Data detail pendidik belum dapat dimuat dari server.';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Gagal memuat data diri pendidik ($e).';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<Map<String, dynamic>?> _fetchFullTeacherDetail(String numericId, String teacherUuid) async {
    // Prioritas 1: Endpoint detail resmi berbasis UUID (mengembalikan seluruh kolom + tanda tangan + kelas BK)
    if (_uuidRegex.hasMatch(teacherUuid)) {
      try {
        final res = await ApiService.get(ApiEndpoints.teacherDetailByUuid(teacherUuid));
        if (res.statusCode == 200) {
          final parsed = jsonDecode(res.body);
          if (parsed is Map<String, dynamic> && parsed['error'] == null) {
            return parsed;
          }
        }
      } catch (e) {
        debugPrint('Error fetching /list/teachers/$teacherUuid: $e');
      }
    }

    // Prioritas 2: Cari UUID dari /list/teachers lalu panggil detail UUID agar tanda tangan & semua field tetap termuat
    try {
      final listRes = await ApiService.get(ApiEndpoints.teachersList);
      if (listRes.statusCode == 200) {
        final listData = jsonDecode(listRes.body);
        if (listData is List) {
          final match = listData.cast<Map<String, dynamic>?>().firstWhere(
                (item) => item != null && item['id']?.toString() == numericId,
                orElse: () => null,
              );
          if (match != null) {
            final foundUuid = (match['teacher_id'] ?? match['teacher_unique_id'] ?? '').toString().trim();
            if (_uuidRegex.hasMatch(foundUuid)) {
              try {
                final detailRes = await ApiService.get(ApiEndpoints.teacherDetailByUuid(foundUuid));
                if (detailRes.statusCode == 200) {
                  final detail = jsonDecode(detailRes.body);
                  if (detail is Map<String, dynamic> && detail['error'] == null) {
                    return detail;
                  }
                }
              } catch (_) {}
            }
            return match;
          }
        }
      }
    } catch (e) {
      debugPrint('Fallback /list/teachers error: $e');
    }

    // Prioritas 3: Fallback dashboard-stats
    try {
      final statsRes = await ApiService.get(ApiEndpoints.teacherDashboardStats(numericId));
      if (statsRes.statusCode == 200) {
        final statsData = jsonDecode(statsRes.body);
        if (statsData is Map<String, dynamic> && statsData['teacher'] is Map<String, dynamic>) {
          return Map<String, dynamic>.from(statsData['teacher']);
        }
      }
    } catch (_) {}

    return null;
  }

  Future<Map<String, dynamic>?> _fetchHomeroomStatus(String numericId) async {
    try {
      final res = await ApiService.get(ApiEndpoints.teacherHomeroomStatus(numericId));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) return data;
      }
    } catch (e) {
      debugPrint('Error fetching homeroom status: $e');
    }
    return null;
  }

  Future<List<dynamic>> _fetchLessons(String numericId) async {
    try {
      final res = await ApiService.get(ApiEndpoints.teacherLessons(numericId));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is List) return data;
      }
    } catch (e) {
      debugPrint('Error fetching teacher lessons: $e');
    }
    return [];
  }

  int get _totalJP {
    int total = 0;
    for (final l in _lessons) {
      final ch = l['credit_hours'];
      if (ch is int) {
        total += ch;
      } else if (ch != null) {
        total += int.tryParse(ch.toString()) ?? 0;
      }
    }
    return total;
  }

  List<String> get _uniqueSubjects {
    final fromLessons = _lessons
        .map((l) => (l['subject_name'] ?? '').toString().trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (fromLessons.isNotEmpty) return fromLessons;
    final raw = (_teacher?['subjects'] ?? '').toString().trim();
    if (raw.isNotEmpty) {
      return raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    return [];
  }

  List<String> get _uniqueClasses {
    final fromLessons = _lessons
        .map((l) => (l['class_name'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList();
    if (fromLessons.isNotEmpty) return fromLessons;
    final raw = (_teacher?['classes'] ?? '').toString().trim();
    if (raw.isNotEmpty) {
      return raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    return [];
  }

  Future<void> _copyToClipboard(String value, String fieldKey, String label) async {
    if (value.trim().isEmpty || value.trim() == '-') return;
    await Clipboard.setData(ClipboardData(text: value.trim()));
    if (!mounted) return;
    setState(() => _copiedField = fieldKey);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label berhasil disalin ke papan klip'),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.primary,
      ),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _copiedField == fieldKey) {
        setState(() => _copiedField = null);
      }
    });
  }

  Future<void> _openEditProfile() async {
    if (_teacher == null) return;
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EditTeacherProfileScreen(
          teacher: _teacher!,
          numericId: (_teacher!['id'] ?? _user?['id'] ?? '').toString(),
        ),
      ),
    );
    if (updated == true) {
      _loadProfile();
    }
  }

  void _showFullPhotoDialog(String? rawUrl, String title) {
    final resolved = ApiEndpoints.resolveMediaUrl(rawUrl);
    if (resolved.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
              child: InteractiveViewer(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: _buildResolvedImage(
                    rawUrl: rawUrl,
                    fit: BoxFit.contain,
                    fallback: const Icon(Icons.person_rounded, size: 80, color: Colors.white54),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _teacher;
    final formattedName = _formatTeacherFullName(t, _user);
    final rawName = (t?['teacher_name'] ?? t?['name'] ?? _user?['name'] ?? '-').toString();
    final frontTitle = (t?['front_title'] ?? '').toString().trim();
    final backTitle = (t?['back_title'] ?? '').toString().trim();
    final nip = (t?['nip'] ?? _user?['nip'] ?? '-').toString().trim();
    final nik = (t?['nik'] ?? _user?['nik'] ?? '-').toString().trim();
    final birthPlace = (t?['birth_place'] ?? '').toString().trim();
    final birthday = (t?['birthday'] ?? '').toString().trim();
    final ageText = _calculateAgeText(birthday);
    final sexRaw = (t?['sex'] ?? 'male').toString().toLowerCase();
    final sexLabel = (sexRaw == 'female' || sexRaw == 'p' || sexRaw == 'perempuan') ? 'Perempuan' : 'Laki-laki';
    final religion = (t?['religion'] ?? '').toString().trim();
    final bloodType = (t?['blood_type'] ?? '').toString().trim();
    final empStatus = (t?['employment_status'] ?? 'Guru').toString().trim();
    final lastEdu = (t?['last_education'] ?? 'S1').toString().trim();
    final teacherType = (t?['teacher_type'] ?? 'guru_mapel').toString().trim();
    final phone = (t?['phone'] ?? '').toString().trim();
    final email = (t?['email'] ?? _user?['email'] ?? '').toString().trim();
    final address = (t?['address'] ?? '').toString().trim();
    final photo = t?['photo']?.toString();
    final signature = t?['signature']?.toString();
    final hasSignature = ApiEndpoints.resolveMediaUrl(signature).isNotEmpty;
    final isActive = t?['is_active'] == null || t?['is_active'] == 1 || t?['is_active'] == true;

    final isHomeroom = _homeroom?['is_homeroom'] == true;
    final homeroomClasses = (_homeroom?['classes'] as List<dynamic>?) ?? [];
    final counselorClasses = (t?['counselor_classes'] as List<dynamic>?) ?? [];

    final roleSubtitle = teacherType == 'guru_bk'
        ? 'Tenaga Pendidik / Guru Bimbingan Konseling (BK)'
        : 'Tenaga Pendidik / Guru Mata Pelajaran';

    final ttlParts = <String>[
      if (birthPlace.isNotEmpty) birthPlace,
      if (birthday.isNotEmpty) _formatDateIndo(birthday),
    ];
    final ttlDisplay = ttlParts.isNotEmpty ? ttlParts.join(', ') : '-';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Profil & Biodata Pendidik',
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
            ),
            Text(
              'Dashboard / Data Diri',
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          if (!_isLoading && _teacher != null)
            IconButton(
              icon: const Icon(Icons.edit_note_rounded, color: AppColors.primary),
              onPressed: _openEditProfile,
              tooltip: 'Edit Data Diri',
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: _loadProfile,
            tooltip: 'Segarkan Data',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null && _teacher == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline_rounded, size: 52, color: AppColors.danger),
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary, fontSize: 13),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: _loadProfile,
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                          icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 18),
                          label: const Text('Coba Lagi', style: TextStyle(color: Colors.white)),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadProfile,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // =======================================================
                        // 1. HERO PROFILE CARD (PERSIS WEB NEXTSIAK)
                        // =======================================================
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.border),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.03),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              // Foto Profil + Status Aktif + Aksi Ganti/Lihat Foto
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      if (ApiEndpoints.resolveMediaUrl(photo).isNotEmpty) {
                                        _showFullPhotoDialog(photo, formattedName);
                                      } else {
                                        _openEditProfile();
                                      }
                                    },
                                    child: Container(
                                      width: 92,
                                      height: 92,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(22),
                                        color: AppColors.primary.withValues(alpha: 0.1),
                                        border: Border.all(color: AppColors.border, width: 2),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.06),
                                            blurRadius: 10,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(20),
                                        child: _buildResolvedImage(
                                          rawUrl: photo,
                                          fit: BoxFit.cover,
                                          fallback: Center(
                                            child: Text(
                                              rawName.isNotEmpty && rawName != '-' ? rawName[0].toUpperCase() : 'G',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 34,
                                                fontWeight: FontWeight.bold,
                                                color: AppColors.primary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  // Status Aktif Dot
                                  Positioned(
                                    bottom: -2,
                                    right: -2,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: isActive ? AppColors.success : Colors.grey,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 2.5),
                                      ),
                                    ),
                                  ),
                                  // Quick Camera Button
                                  Positioned(
                                    top: -6,
                                    right: -6,
                                    child: InkWell(
                                      onTap: _openEditProfile,
                                      borderRadius: BorderRadius.circular(14),
                                      child: Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: AppColors.primary,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 2),
                                        ),
                                        child: const Icon(Icons.camera_alt_rounded, size: 13, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),

                              // Badges Row (5 Pill Chips seperti Web)
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                alignment: WrapAlignment.center,
                                children: [
                                  _buildPillBadge(
                                    icon: Icons.work_outline_rounded,
                                    label: empStatus.isNotEmpty ? empStatus : 'Guru',
                                    color: empStatus == 'PNS'
                                        ? AppColors.success
                                        : (empStatus == 'PPPK' ? AppColors.primary : AppColors.warning),
                                  ),
                                  _buildPillBadge(
                                    icon: Icons.school_outlined,
                                    label: 'Pendidikan ${lastEdu.isNotEmpty ? lastEdu : 'S1'}',
                                    color: const Color(0xFF1B3B6F),
                                  ),
                                  _buildPillBadge(
                                    icon: sexLabel == 'Perempuan' ? Icons.female_rounded : Icons.male_rounded,
                                    label: sexLabel,
                                    color: AppColors.textSecondary,
                                  ),
                                  if (bloodType.isNotEmpty)
                                    _buildPillBadge(
                                      icon: Icons.water_drop_outlined,
                                      label: 'Gol. $bloodType',
                                      color: const Color(0xFFE11D48),
                                    ),
                                  if (religion.isNotEmpty)
                                    _buildPillBadge(
                                      icon: Icons.auto_awesome_outlined,
                                      label: religion,
                                      color: const Color(0xFF0D9488),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),

                              // Nama Lengkap & Gelar
                              Text(
                                formattedName,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 19,
                                  color: AppColors.textPrimary,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                roleSubtitle,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 14),

                              // NIP & NIK Copyable Chips
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  _buildCopyChip(
                                    icon: Icons.badge_outlined,
                                    iconColor: AppColors.primary,
                                    label: 'NIP',
                                    value: nip.isNotEmpty ? nip : '-',
                                    fieldKey: 'nip',
                                  ),
                                  _buildCopyChip(
                                    icon: Icons.fingerprint_rounded,
                                    iconColor: const Color(0xFF1B3B6F),
                                    label: 'NIK',
                                    value: nik.isNotEmpty ? nik : '-',
                                    fieldKey: 'nik',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),

                              // Tombol Edit Data Diri
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: _openEditProfile,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    elevation: 0,
                                  ),
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  label: Text(
                                    'Edit Data Diri & Kepegawaian',
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // =======================================================
                        // 2. CARD 1: IDENTITAS & KEPENDUDUKAN
                        // =======================================================
                        _buildSectionCard(
                          icon: Icons.badge_outlined,
                          iconBg: AppColors.primary.withValues(alpha: 0.1),
                          iconColor: AppColors.primary,
                          title: 'Identitas & Kependudukan',
                          subtitle: 'Data identitas pribadi resmi pendidik',
                          actionLabel: 'Ubah',
                          onActionTap: _openEditProfile,
                          child: Column(
                            children: [
                              _buildDataRow('Nama Lengkap (Asli)', rawName.isNotEmpty ? rawName : '-'),
                              _buildDivider(),
                              _buildDataRow(
                                'Gelar Depan / Belakang',
                                '${frontTitle.isNotEmpty ? frontTitle : '-'} / ${backTitle.isNotEmpty ? backTitle : '-'}',
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'NIP (Pegawai)',
                                nip.isNotEmpty ? nip : '-',
                                icon: Icons.credit_card_outlined,
                                isMono: true,
                                onCopy: (nip.isNotEmpty && nip != '-') ? () => _copyToClipboard(nip, 'nip_row', 'NIP') : null,
                                isCopied: _copiedField == 'nip_row',
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'NIK (Kependudukan)',
                                nik.isNotEmpty ? nik : '-',
                                icon: Icons.fingerprint_rounded,
                                isMono: true,
                                onCopy: (nik.isNotEmpty && nik != '-') ? () => _copyToClipboard(nik, 'nik_row', 'NIK') : null,
                                isCopied: _copiedField == 'nik_row',
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Tempat, Tanggal Lahir',
                                ageText != null ? '$ttlDisplay ($ageText)' : ttlDisplay,
                                icon: Icons.calendar_today_outlined,
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Jenis Kelamin',
                                sexLabel,
                                icon: sexLabel == 'Perempuan' ? Icons.female_rounded : Icons.male_rounded,
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Agama',
                                religion.isNotEmpty ? religion : '-',
                                icon: Icons.auto_awesome_outlined,
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Golongan Darah',
                                bloodType.isNotEmpty ? 'Golongan $bloodType' : '-',
                                icon: Icons.water_drop_outlined,
                                iconColor: const Color(0xFFE11D48),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // =======================================================
                        // 3. CARD 2: KONTAK & DOMISILI
                        // =======================================================
                        _buildSectionCard(
                          icon: Icons.phone_outlined,
                          iconBg: AppColors.success.withValues(alpha: 0.1),
                          iconColor: AppColors.success,
                          title: 'Kontak & Domisili',
                          subtitle: 'Saluran komunikasi dan alamat tempat tinggal',
                          actionLabel: 'Ubah',
                          onActionTap: _openEditProfile,
                          child: Column(
                            children: [
                              _buildDataRow(
                                'Nomor HP / WhatsApp',
                                phone.isNotEmpty ? phone : '-',
                                icon: Icons.phone_android_rounded,
                                iconColor: AppColors.success,
                                onCopy: phone.isNotEmpty ? () => _copyToClipboard(phone, 'phone', 'Nomor HP') : null,
                                isCopied: _copiedField == 'phone',
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Alamat Email',
                                email.isNotEmpty ? email : '-',
                                icon: Icons.email_outlined,
                                iconColor: AppColors.primary,
                                onCopy: email.isNotEmpty ? () => _copyToClipboard(email, 'email', 'Email') : null,
                                isCopied: _copiedField == 'email',
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Alamat Lengkap',
                                address.isNotEmpty ? address : '-',
                                icon: Icons.location_on_outlined,
                                iconColor: const Color(0xFFE11D48),
                                multiline: true,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // =======================================================
                        // 4. CARD 3: KEPEGAWAIAN & PERWALIAN
                        // =======================================================
                        _buildSectionCard(
                          icon: Icons.work_outline_rounded,
                          iconBg: const Color(0xFF1B3B6F).withValues(alpha: 0.1),
                          iconColor: const Color(0xFF1B3B6F),
                          title: 'Kepegawaian & Perwalian',
                          subtitle: 'Status dinas dan peran wali kelas',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Status Kepegawaian',
                                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppColors.success.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
                                    ),
                                    child: Text(
                                      empStatus.isNotEmpty ? empStatus : 'PNS',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.success,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Pendidikan Terakhir',
                                lastEdu.isNotEmpty ? lastEdu : 'S1',
                                icon: Icons.school_outlined,
                              ),
                              _buildDivider(),
                              _buildDataRow(
                                'Jenis Pendidik',
                                teacherType == 'guru_bk' ? 'Guru Bimbingan Konseling (BK)' : 'Guru Mata Pelajaran',
                                icon: Icons.person_outline_rounded,
                              ),
                              _buildDivider(),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.supervisor_account_rounded, size: 16, color: AppColors.warning),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Status Wali Kelas',
                                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    isHomeroom ? 'Wali Kelas Aktif' : 'Bukan Wali Kelas',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: isHomeroom ? AppColors.textPrimary : AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                              if (isHomeroom && homeroomClasses.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                ...homeroomClasses.map((cls) {
                                  final cName = cls['class_name']?.toString() ?? '-';
                                  final cStudents = cls['total_students'] ?? 0;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: InkWell(
                                      onTap: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const TeacherHomeroomScreen()),
                                        );
                                      },
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFFBEB),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(color: const Color(0xFFFDE68A)),
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  width: 8,
                                                  height: 8,
                                                  decoration: const BoxDecoration(
                                                    color: AppColors.warning,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  'Kelas $cName',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 13,
                                                    color: const Color(0xFF78350F),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            Row(
                                              children: [
                                                Text(
                                                  '$cStudents Siswa Binaan',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: const Color(0xFF92400E),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                const Icon(Icons.arrow_forward_rounded, size: 14, color: Color(0xFF92400E)),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ],
                              if (counselorClasses.isNotEmpty) ...[
                                _buildDivider(),
                                Text(
                                  'Kelas Binaan BK:',
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: counselorClasses.map((cc) {
                                    final cId = int.tryParse('${cc['class_id'] ?? cc['id'] ?? ''}');
                                    return InkWell(
                                      onTap: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => TeacherCounselorClassesScreen(initialClassId: cId),
                                        ),
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEEF2F8),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: const Color(0xFFD3DCEB)),
                                        ),
                                        child: Text(
                                          cc['class_name']?.toString() ?? '-',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: const Color(0xFF1A2B4C),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // =======================================================
                        // 5. CARD 4: PENUGASAN AKADEMIK / LAYANAN BK
                        // =======================================================
                        if (teacherType == 'guru_bk' && _totalJP == 0)
                          _buildSectionCard(
                            icon: Icons.psychology_rounded,
                            iconBg: const Color(0xFF1B3B6F).withValues(alpha: 0.1),
                            iconColor: const Color(0xFF1B3B6F),
                            title: 'Penugasan Bimbingan Konseling (BK)',
                            subtitle: 'Rombongan belajar binaan pada semester aktif',
                            actionLabel: 'Lihat Kelas ›',
                            onActionTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const TeacherCounselorClassesScreen()),
                              );
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1B3B6F).withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: const Color(0xFF1B3B6F).withValues(alpha: 0.2)),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.groups_rounded, size: 18, color: Color(0xFF1B3B6F)),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Total Kelas Binaan BK',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF121F38),
                                            ),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        '${counselorClasses.length} Rombel',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF1B3B6F),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          _buildSectionCard(
                          icon: Icons.menu_book_rounded,
                          iconBg: AppColors.success.withValues(alpha: 0.1),
                          iconColor: AppColors.success,
                          title: 'Penugasan Akademik',
                          subtitle: 'Mata pelajaran dan kelas yang diampu',
                          actionLabel: 'Lihat Jadwal ›',
                          onActionTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const TeacherScheduleScreen()),
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Total Beban JP Banner
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.access_time_filled_rounded, size: 18, color: AppColors.primary),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Total Beban Mengajar',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.primaryDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      '$_totalJP JP / Minggu',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),

                              // Mata Pelajaran
                              Text(
                                'Mata Pelajaran:',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _uniqueSubjects.isNotEmpty
                                  ? Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: _uniqueSubjects
                                          .map(
                                            (s) => Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFEEF2F8),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(color: const Color(0xFFD3DCEB)),
                                              ),
                                              child: Text(
                                                s,
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: const Color(0xFF1A2B4C),
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    )
                                  : Text(
                                      'Belum ada penugasan mapel',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontStyle: FontStyle.italic,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                              const SizedBox(height: 14),

                              // Rombongan Belajar
                              Text(
                                'Rombongan Belajar:',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _uniqueClasses.isNotEmpty
                                  ? Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: _uniqueClasses
                                          .map(
                                            (c) => Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFECFDF5),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(color: const Color(0xFFA7F3D0)),
                                              ),
                                              child: Text(
                                                c,
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: const Color(0xFF047857),
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    )
                                  : Text(
                                      'Belum ada kelas ajar',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontStyle: FontStyle.italic,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // =======================================================
                        // 6. CARD 5: TANDA TANGAN DIGITAL PENDIDIK
                        // =======================================================
                        _buildSectionCard(
                          icon: Icons.draw_outlined,
                          iconBg: const Color(0xFF0D9488).withValues(alpha: 0.1),
                          iconColor: const Color(0xFF0D9488),
                          title: 'Tanda Tangan Digital Pendidik',
                          subtitle: 'Digunakan pada dokumen & surat dinas cetak',
                          trailingWidget: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: hasSignature ? const Color(0xFFECFDF5) : Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: hasSignature ? const Color(0xFFA7F3D0) : Colors.grey.shade300,
                              ),
                            ),
                            child: Text(
                              hasSignature ? 'Terpasang' : 'Belum Diunggah',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: hasSignature ? const Color(0xFF047857) : AppColors.textSecondary,
                              ),
                            ),
                          ),
                          child: Column(
                            children: [
                              GestureDetector(
                                onTap: hasSignature ? () => _showFullPhotoDialog(signature, 'Tanda Tangan Digital') : _openEditProfile,
                                child: Container(
                                  width: double.infinity,
                                  height: 112,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF3F5F9),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: AppColors.border, width: 1.2),
                                  ),
                                  child: hasSignature
                                      ? Center(
                                          child: _buildResolvedImage(
                                            rawUrl: signature,
                                            fit: BoxFit.contain,
                                            fallback: _buildEmptySignaturePlaceholder(),
                                          ),
                                        )
                                      : _buildEmptySignaturePlaceholder(),
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: _openEditProfile,
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: const Color(0xFFECFDF5),
                                    foregroundColor: const Color(0xFF065F46),
                                    side: const BorderSide(color: Color(0xFFA7F3D0)),
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  icon: const Icon(Icons.edit_outlined, size: 16),
                                  label: Text(
                                    hasSignature ? 'Perbarui Tanda Tangan' : 'Unggah Tanda Tangan Sekarang',
                                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
    );
  }

  Widget _buildEmptySignaturePlaceholder() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.draw_outlined, size: 30, color: Colors.grey.shade400),
        const SizedBox(height: 6),
        Text(
          'Belum ada tanda tangan yang diunggah',
          style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
        ),
      ],
    );
  }

  Widget _buildPillBadge({required IconData icon, required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildCopyChip({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    required String fieldKey,
  }) {
    final canCopy = value.isNotEmpty && value != '-';
    final isCopied = _copiedField == fieldKey;

    return InkWell(
      onTap: canCopy ? () => _copyToClipboard(value, fieldKey, label) : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF3F5F9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: iconColor),
            const SizedBox(width: 6),
            Text(
              '$label: ',
              style: GoogleFonts.plusJakartaSans(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textMuted),
            ),
            Text(
              value,
              style: GoogleFonts.jetBrainsMono(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
            ),
            if (canCopy) ...[
              const SizedBox(width: 6),
              Icon(
                isCopied ? Icons.check_circle_rounded : Icons.copy_rounded,
                size: 13,
                color: isCopied ? AppColors.success : AppColors.textMuted,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onActionTap,
    Widget? trailingWidget,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(11)),
                child: Icon(icon, size: 19, color: iconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              if (trailingWidget != null)
                trailingWidget
              else if (actionLabel != null && onActionTap != null)
                TextButton(
                  onPressed: onActionTap,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    actionLabel,
                    style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary),
                  ),
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppColors.border),
          ),
          child,
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Divider(height: 1, color: Color(0xFFF1F5F9)),
    );
  }

  Widget _buildDataRow(
    String label,
    String value, {
    IconData? icon,
    Color? iconColor,
    bool isMono = false,
    bool multiline = false,
    VoidCallback? onCopy,
    bool isCopied = false,
  }) {
    final valueStyle = isMono
        ? GoogleFonts.jetBrainsMono(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textPrimary)
        : GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary, height: 1.4);

    if (multiline) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: iconColor ?? AppColors.textMuted),
                const SizedBox(width: 6),
              ],
              Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 4),
          Text(value, style: valueStyle),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: iconColor ?? AppColors.textMuted),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 6,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: valueStyle,
                ),
              ),
              if (onCopy != null) ...[
                const SizedBox(width: 6),
                InkWell(
                  onTap: onCopy,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      isCopied ? Icons.check_circle_rounded : Icons.copy_rounded,
                      size: 14,
                      color: isCopied ? AppColors.success : AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// HALAMAN EDIT DATA DIRI & KEPEGAWAIAN PENDIDIK (LENGKAP PERSIS VERSI WEB)
// ============================================================================
class EditTeacherProfileScreen extends StatefulWidget {
  final Map<String, dynamic> teacher;
  final String numericId;

  const EditTeacherProfileScreen({
    super.key,
    required this.teacher,
    required this.numericId,
  });

  @override
  State<EditTeacherProfileScreen> createState() => _EditTeacherProfileScreenState();
}

class _EditTeacherProfileScreenState extends State<EditTeacherProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();

  late TextEditingController _frontTitleCtrl;
  late TextEditingController _nameCtrl;
  late TextEditingController _backTitleCtrl;
  late TextEditingController _nipCtrl;
  late TextEditingController _nikCtrl;
  late TextEditingController _birthPlaceCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _addressCtrl;

  late String _birthday;
  late String _sex;
  late String _religion;
  late String _bloodType;
  late String _employmentStatus;
  late String _lastEducation;

  String _photoUrl = '';
  Uint8List? _photoPreviewBytes;
  bool _isUploadingPhoto = false;

  String _signatureData = '';
  Uint8List? _signaturePreviewBytes;
  bool _isProcessingSignature = false;

  bool _isSaving = false;

  final List<String> _empStatusOptions = ['PNS', 'PPPK', 'Kontrak', 'Honorer'];
  final List<String> _educationOptions = ['S1', 'S2', 'S3', 'D4', 'D3', 'SMA/SMK'];
  final List<String> _religionOptions = ['Hindu', 'Islam', 'Kristen', 'Katolik', 'Buddha', 'Konghucu'];
  final List<String> _bloodTypeOptions = ['A', 'B', 'AB', 'O'];

  @override
  void initState() {
    super.initState();
    final t = widget.teacher;
    _frontTitleCtrl = TextEditingController(text: (t['front_title'] ?? '').toString());
    _nameCtrl = TextEditingController(text: (t['teacher_name'] ?? t['name'] ?? '').toString());
    _backTitleCtrl = TextEditingController(text: (t['back_title'] ?? '').toString());
    _nipCtrl = TextEditingController(text: (t['nip'] ?? '').toString());
    _nikCtrl = TextEditingController(text: (t['nik'] ?? '').toString());
    _birthPlaceCtrl = TextEditingController(text: (t['birth_place'] ?? '').toString());
    _phoneCtrl = TextEditingController(text: (t['phone'] ?? '').toString());
    _emailCtrl = TextEditingController(text: (t['email'] ?? '').toString());
    _addressCtrl = TextEditingController(text: (t['address'] ?? '').toString());

    final rawBday = (t['birthday'] ?? '').toString().trim();
    _birthday = rawBday.length >= 10 ? rawBday.substring(0, 10) : rawBday;

    final rawSex = (t['sex'] ?? 'male').toString().toLowerCase();
    _sex = (rawSex == 'female' || rawSex == 'p' || rawSex == 'perempuan') ? 'female' : 'male';

    _religion = (t['religion'] ?? 'Hindu').toString().trim();
    if (_religion.isEmpty) _religion = 'Hindu';

    _bloodType = (t['blood_type'] ?? 'O').toString().trim();
    if (_bloodType.isEmpty) _bloodType = 'O';

    _employmentStatus = (t['employment_status'] ?? 'PNS').toString().trim();
    if (_employmentStatus.isEmpty) _employmentStatus = 'PNS';

    _lastEducation = (t['last_education'] ?? 'S1').toString().trim();
    if (_lastEducation.isEmpty) _lastEducation = 'S1';

    _photoUrl = (t['photo'] ?? '').toString().trim();
    if (_photoUrl == '/avatar.png' || _photoUrl == '/placeholder-image.png') {
      _photoUrl = '';
    }
    _signatureData = (t['signature'] ?? '').toString().trim();
  }

  @override
  void dispose() {
    _frontTitleCtrl.dispose();
    _nameCtrl.dispose();
    _backTitleCtrl.dispose();
    _nipCtrl.dispose();
    _nikCtrl.dispose();
    _birthPlaceCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 500,
        maxHeight: 500,
        imageQuality: 85,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      setState(() {
        _photoPreviewBytes = bytes;
        _isUploadingPhoto = true;
      });

      final base64Image = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      final body = <String, dynamic>{
        'image': base64Image,
        'category': 'teachers',
      };
      if (_photoUrl.contains('/static/uploads/')) {
        body['old_photo'] = _photoUrl;
      }

      final res = await ApiService.post(ApiEndpoints.uploadFile, body);
      final data = jsonDecode(res.body);

      if ((res.statusCode == 200 || res.statusCode == 201) && data['url'] != null) {
        if (!mounted) return;
        setState(() {
          _photoUrl = data['url'].toString();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.success,
            content: Text('Foto profil berhasil dikompresi dan diunggah!'),
          ),
        );
      } else {
        throw Exception(data['error'] ?? 'Gagal mengunggah foto ke server');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal mengunggah foto: $e')),
      );
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  Future<void> _pickSignature(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 600,
        maxHeight: 600,
        imageQuality: 90,
      );
      if (picked == null) return;

      setState(() => _isProcessingSignature = true);
      final bytes = await picked.readAsBytes();
      final lowerName = picked.name.toLowerCase();
      final mime = lowerName.endsWith('.png') ? 'image/png' : 'image/jpeg';
      final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';

      if (!mounted) return;
      setState(() {
        _signaturePreviewBytes = bytes;
        _signatureData = dataUri;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppColors.success,
          content: Text('Tanda tangan siap disimpan bersama profil.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal memproses tanda tangan: $e')),
      );
    } finally {
      if (mounted) setState(() => _isProcessingSignature = false);
    }
  }

  void _showImageSourceSheet({required String title, required void Function(ImageSource) onPick}) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(title, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFEFF6FF),
                    child: Icon(Icons.photo_library_rounded, color: AppColors.primary),
                  ),
                  title: const Text('Pilih dari Galeri / Berkas'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onPick(ImageSource.gallery);
                  },
                ),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFECFDF5),
                    child: Icon(Icons.camera_alt_rounded, color: AppColors.success),
                  ),
                  title: const Text('Ambil dari Kamera'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onPick(ImageSource.camera);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _selectBirthday() async {
    final initial = DateTime.tryParse(_birthday) ?? DateTime(1990, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1945),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      final y = picked.year.toString().padLeft(4, '0');
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      setState(() => _birthday = '$y-$m-$d');
    }
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;
    if (widget.numericId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: AppColors.danger, content: Text('ID pendidik tidak valid.')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final payload = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'front_title': _frontTitleCtrl.text.trim().isEmpty ? null : _frontTitleCtrl.text.trim(),
        'back_title': _backTitleCtrl.text.trim().isEmpty ? null : _backTitleCtrl.text.trim(),
        'nip': _nipCtrl.text.trim().isEmpty ? null : _nipCtrl.text.trim(),
        'nik': _nikCtrl.text.trim().isEmpty ? null : _nikCtrl.text.trim(),
        'birth_place': _birthPlaceCtrl.text.trim().isEmpty ? null : _birthPlaceCtrl.text.trim(),
        'birthday': _birthday.isEmpty ? null : _birthday,
        'sex': _sex,
        'religion': _religion,
        'blood_type': _bloodType,
        'employment_status': _employmentStatus,
        'last_education': _lastEducation,
        'phone': _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
        'email': _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
        'address': _addressCtrl.text.trim().isEmpty ? null : _addressCtrl.text.trim(),
        'photo': _photoUrl.trim().isEmpty ? null : _photoUrl.trim(),
        'signature': _signatureData.trim().isEmpty ? null : _signatureData.trim(),
      };

      final res = await ApiService.put(ApiEndpoints.teacherUpdate(widget.numericId), payload);
      Map<String, dynamic> resJson = {};
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) resJson = decoded;
      } catch (_) {}

      if (res.statusCode == 200) {
        // Sinkronisasi data sesi lokal seperti Web localStorage.siak_user
        final storedUser = await StorageService.getUser();
        if (storedUser != null) {
          final merged = Map<String, dynamic>.from(storedUser);
          final fullNameParts = [
            if (payload['front_title'] != null) payload['front_title'],
            payload['name'],
            if (payload['back_title'] != null) payload['back_title'],
          ];
          merged['name'] = fullNameParts.join(' ').trim();
          merged['nip'] = payload['nip'];
          merged['nik'] = payload['nik'];
          merged['email'] = payload['email'];
          merged['photo'] = payload['photo'] ?? merged['photo'];
          merged['employment_status'] = payload['employment_status'];
          await StorageService.saveUser(merged);
        }

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.success,
            content: Text('Data diri dan biodata pendidik berhasil diperbarui!'),
          ),
        );
        Navigator.pop(context, true);
      } else {
        throw Exception(resJson['error'] ?? resJson['detail'] ?? 'Gagal memperbarui data diri (Status ${res.statusCode}).');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppColors.danger, content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  List<String> _withCurrentValue(List<String> base, String current) {
    if (current.isNotEmpty && !base.contains(current)) {
      return [current, ...base];
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final empItems = _withCurrentValue(_empStatusOptions, _employmentStatus);
    final eduItems = _withCurrentValue(_educationOptions, _lastEducation);
    final relItems = _withCurrentValue(_religionOptions, _religion);
    final bloodItems = _withCurrentValue(_bloodTypeOptions, _bloodType);

    final hasPhoto = _photoPreviewBytes != null || ApiEndpoints.resolveMediaUrl(_photoUrl).isNotEmpty;
    final hasSig = _signaturePreviewBytes != null || ApiEndpoints.resolveMediaUrl(_signatureData).isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(
          'Edit Data Diri & Kepegawaian',
          style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: OutlinedButton(
                  onPressed: _isSaving ? null : () => Navigator.pop(context, false),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Batal', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 6,
                child: ElevatedButton.icon(
                  onPressed: (_isSaving || _isUploadingPhoto || _isProcessingSignature) ? null : _handleSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _isSaving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(
                    _isSaving ? 'Menyimpan...' : 'Simpan Perubahan',
                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // FOTO PROFIL PENDIDIK
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        Container(
                          width: 78,
                          height: 78,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: _buildResolvedImage(
                              rawUrl: _photoUrl,
                              memoryBytes: _photoPreviewBytes,
                              fit: BoxFit.cover,
                              fallback: const Icon(Icons.person_rounded, size: 40, color: AppColors.primary),
                            ),
                          ),
                        ),
                        if (_isUploadingPhoto)
                          Positioned.fill(
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const Center(
                                child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Foto Profil Pendidik',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Otomatis dikompresi agar tajam & hemat memori.',
                            style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              ElevatedButton.icon(
                                onPressed: _isUploadingPhoto
                                    ? null
                                    : () => _showImageSourceSheet(
                                          title: 'Pilih Sumber Foto Profil',
                                          onPick: _pickAndUploadPhoto,
                                        ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.cloud_upload_outlined, size: 15),
                                label: Text(hasPhoto ? 'Ganti Foto' : 'Pilih Foto', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                              if (hasPhoto)
                                OutlinedButton.icon(
                                  onPressed: _isUploadingPhoto
                                      ? null
                                      : () => setState(() {
                                            _photoUrl = '';
                                            _photoPreviewBytes = null;
                                          }),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.danger,
                                    side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    minimumSize: Size.zero,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                                  label: const Text('Hapus', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // TANDA TANGAN DIGITAL PENDIDIK
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.draw_outlined, size: 18, color: Color(0xFF047857)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tanda Tangan Digital Pendidik',
                            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Dicantumkan pada dokumen cetak resmi (Rombel, Jurnal Mengajar, Jadwal). Disarankan format PNG transparan.',
                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      height: 86,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: _isProcessingSignature
                          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                          : hasSig
                              ? _buildResolvedImage(
                                  rawUrl: _signatureData,
                                  memoryBytes: _signaturePreviewBytes,
                                  fit: BoxFit.contain,
                                  fallback: const Center(child: Text('Belum Ada TTD', style: TextStyle(fontSize: 11, color: Colors.grey))),
                                )
                              : const Center(child: Text('Belum Ada Tanda Tangan', style: TextStyle(fontSize: 11, color: Colors.grey))),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isProcessingSignature
                              ? null
                              : () => _showImageSourceSheet(
                                    title: 'Unggah Tanda Tangan Digital',
                                    onPick: _pickSignature,
                                  ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            minimumSize: Size.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.cloud_upload_outlined, size: 15),
                          label: Text(hasSig ? 'Ganti Tanda Tangan' : 'Unggah Tanda Tangan', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                        if (hasSig)
                          OutlinedButton.icon(
                            onPressed: _isProcessingSignature
                                ? null
                                : () => setState(() {
                                      _signatureData = '';
                                      _signaturePreviewBytes = null;
                                    }),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.delete_outline_rounded, size: 15),
                            label: const Text('Hapus', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // SEKSI 1: DATA KEPEGAWAIAN & IDENTITAS
              _buildFormSectionHeader(Icons.work_outline_rounded, '1. Data Kepegawaian & Identitas'),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildTextField(controller: _frontTitleCtrl, label: 'Gelar Depan', hint: 'Dr. / Drs.'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildTextField(controller: _backTitleCtrl, label: 'Gelar Belakang', hint: 'S.Pd., M.Kom.'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _nameCtrl,
                label: 'Nama Lengkap *',
                hint: 'Nama asli tanpa gelar',
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Nama lengkap wajib diisi' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildDropdown(
                      label: 'Status Kepegawaian *',
                      value: _employmentStatus,
                      items: empItems,
                      onChanged: (v) => setState(() => _employmentStatus = v ?? 'PNS'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildDropdown(
                      label: 'Pendidikan Terakhir *',
                      value: _lastEducation,
                      items: eduItems,
                      onChanged: (v) => setState(() => _lastEducation = v ?? 'S1'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildTextField(controller: _nipCtrl, label: 'NIP (Nomor Induk Pegawai)', hint: 'Masukkan NIP'),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _nikCtrl,
                label: 'NIK (Nomor Induk Kependudukan)',
                hint: 'Masukkan NIK 16 digit',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 22),

              // SEKSI 2: BIODATA PRIBADI
              _buildFormSectionHeader(Icons.badge_outlined, '2. Biodata Pribadi'),
              const SizedBox(height: 12),
              _buildTextField(controller: _birthPlaceCtrl, label: 'Tempat Lahir', hint: 'Kota / Kabupaten Lahir'),
              const SizedBox(height: 12),
              InkWell(
                onTap: _selectBirthday,
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Tanggal Lahir',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18, color: AppColors.primary),
                  ),
                  child: Text(
                    _birthday.isNotEmpty ? _formatDateIndo(_birthday) : 'Pilih tanggal lahir',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      color: _birthday.isNotEmpty ? AppColors.textPrimary : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _sex,
                      decoration: InputDecoration(
                        labelText: 'Jenis Kelamin',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'male', child: Text('Laki-laki', style: TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 'female', child: Text('Perempuan', style: TextStyle(fontSize: 13))),
                      ],
                      onChanged: (v) => setState(() => _sex = v ?? 'male'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildDropdown(
                      label: 'Gol. Darah',
                      value: _bloodType,
                      items: bloodItems,
                      onChanged: (v) => setState(() => _bloodType = v ?? 'O'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildDropdown(
                label: 'Agama',
                value: _religion,
                items: relItems,
                onChanged: (v) => setState(() => _religion = v ?? 'Hindu'),
              ),
              const SizedBox(height: 22),

              // SEKSI 3: KONTAK & DOMISILI
              _buildFormSectionHeader(Icons.phone_outlined, '3. Kontak & Domisili'),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _phoneCtrl,
                label: 'Nomor HP / WhatsApp',
                hint: 'Contoh: 08123456789',
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _emailCtrl,
                label: 'Alamat Email',
                hint: 'email@sekolah.sch.id',
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _addressCtrl,
                label: 'Alamat Tempat Tinggal',
                hint: 'Jl. ..., Kelurahan, Kecamatan...',
                maxLines: 3,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFormSectionHeader(IconData icon, String title) {
    return Container(
      padding: const EdgeInsets.only(bottom: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      validator: validator,
      style: GoogleFonts.plusJakartaSans(fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }

  Widget _buildDropdown({
    required String label,
    required String value,
    required List<String> items,
    required void Function(String?) onChanged,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      ),
      items: items
          .map((item) => DropdownMenuItem<String>(
                value: item,
                child: Text(item, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
              ))
          .toList(),
      onChanged: onChanged,
    );
  }
}
