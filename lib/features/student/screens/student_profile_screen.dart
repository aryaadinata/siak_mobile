import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';
import '../widgets/student_card_dialog.dart';

class StudentProfileScreen extends StatefulWidget {
  const StudentProfileScreen({super.key});

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  static const List<String> _religions = [
    'Islam',
    'Kristen',
    'Katolik',
    'Hindu',
    'Buddha',
    'Konghucu',
    'Lainnya',
  ];

  static const List<String> _bloodTypes = ['A', 'B', 'AB', 'O', '-'];

  UserModel? _user;
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _profileData;
  int? _activeYearId;

  @override
  void initState() {
    super.initState();
    _initAndFetch();
  }

  Future<void> _initAndFetch() async {
    final userData = await StorageService.getUser();
    if (userData != null) {
      _user = UserModel.fromJson(userData);
    }
    try {
      final yrRes = await ApiService.get(ApiEndpoints.activeAcademicYear);
      if (yrRes.statusCode == 200) {
        final yrJson = jsonDecode(yrRes.body);
        if (yrJson is Map<String, dynamic>) {
          _activeYearId = int.tryParse('${yrJson['id'] ?? yrJson['data']?['id'] ?? ''}');
        }
      }
    } catch (_) {}
    await _fetchProfile();
  }

  Future<void> _fetchProfile() async {
    if (_user == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final res = await ApiService.get(
        ApiEndpoints.studentProfileDetail(_user!.id, academicYearId: _activeYearId),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true) {
          if (mounted) setState(() => _profileData = decoded);
        } else {
          if (mounted) setState(() => _errorMessage = decoded['error']?.toString() ?? 'Gagal memuat data diri.');
        }
      } else {
        if (mounted) setState(() => _errorMessage = 'Gagal memuat data diri (Status: ${res.statusCode}).');
      }
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Gagal menghubungi server ($e).');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatDateId(String? raw) {
    if (raw == null || raw.isEmpty || raw == '-') return '-';
    final parts = raw.split('T').first.split('-');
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
    final monthName = (m >= 1 && m <= 12) ? months[m] : parts[1];
    return '${parts[2]} $monthName ${parts[0]}';
  }

  void _showStudentCardDialog() {
    final student = _profileData?['student'] as Map<String, dynamic>?;
    if (student == null) return;
    final cls = _profileData?['class'] as Map<String, dynamic>?;
    showDialog(
      context: context,
      builder: (_) => StudentCardDialog(
        student: student,
        classInfo: cls,
      ),
    );
  }

  Future<void> _showEditProfileDialog() async {
    final student = _profileData?['student'] as Map<String, dynamic>?;
    if (student == null) return;

    final phoneCtrl = TextEditingController(text: student['phone']?.toString() ?? '');
    final emailCtrl = TextEditingController(text: student['email']?.toString() ?? '');
    final addressCtrl = TextEditingController(text: student['address']?.toString() ?? '');
    final schoolOriginCtrl = TextEditingController(text: student['school_origin']?.toString() ?? '');

    String selectedReligion = student['religion']?.toString() ?? 'Hindu';
    if (!_religions.contains(selectedReligion)) selectedReligion = 'Hindu';

    String selectedBlood = student['blood_type']?.toString() ?? 'O';
    if (!_bloodTypes.contains(selectedBlood)) selectedBlood = '-';

    String currentPhoto = student['photo']?.toString() ?? '';
    bool isUploading = false;
    bool isSaving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final previewUrl = ApiEndpoints.resolveMediaUrl(currentPhoto);

          Future<void> pickAndUploadPhoto(ImageSource source) async {
            final picker = ImagePicker();
            final picked = await picker.pickImage(
              source: source,
              maxWidth: 900,
              maxHeight: 900,
              imageQuality: 80,
            );
            if (picked == null) return;

            setModalState(() => isUploading = true);
            try {
              final token = await StorageService.getToken();
              final request = http.MultipartRequest('POST', Uri.parse(ApiEndpoints.uploadFile));
              if (token != null && token.isNotEmpty) {
                request.headers['Authorization'] = 'Bearer $token';
              }
              request.fields['category'] = 'students';
              if (currentPhoto.contains('/static/uploads/')) {
                request.fields['old_photo'] = currentPhoto;
              }
              request.files.add(await http.MultipartFile.fromPath('file', picked.path));

              final streamed = await request.send();
              final body = await streamed.stream.bytesToString();
              final jsonRes = jsonDecode(body);
              if (streamed.statusCode >= 200 && streamed.statusCode < 300 && jsonRes['url'] != null) {
                setModalState(() => currentPhoto = jsonRes['url'].toString());
              } else {
                throw Exception(jsonRes['error'] ?? 'Gagal mengunggah foto');
              }
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(backgroundColor: AppColors.danger, content: Text('Upload foto gagal: $e')),
                );
              }
            } finally {
              if (ctx.mounted) setModalState(() => isUploading = false);
            }
          }

          Future<void> submitEdit() async {
            setModalState(() => isSaving = true);
            try {
              final payload = {
                'student_id': student['id'],
                'phone': phoneCtrl.text.trim(),
                'email': emailCtrl.text.trim(),
                'address': addressCtrl.text.trim(),
                'religion': selectedReligion,
                'blood_type': selectedBlood,
                'school_origin': schoolOriginCtrl.text.trim(),
                'photo': currentPhoto,
              };
              final res = await ApiService.put(ApiEndpoints.studentProfileUpdate, payload);
              final resData = jsonDecode(res.body);
              if (res.statusCode == 200 && resData['success'] == true) {
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      backgroundColor: AppColors.success,
                      content: Text('Data diri siswa berhasil diperbarui!'),
                    ),
                  );
                }
                await _fetchProfile();
              } else {
                throw Exception(resData['error'] ?? 'Gagal menyimpan data diri.');
              }
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal: $e')),
                );
              }
            } finally {
              if (ctx.mounted) setModalState(() => isSaving = false);
            }
          }

          return Dialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 480,
                maxHeight: MediaQuery.of(ctx).size.height * 0.86,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    color: AppColors.primary,
                    child: Row(
                      children: [
                        const Icon(Icons.edit_note_rounded, color: Colors.white, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Edit Data Diri Siswa',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: (isSaving || isUploading) ? null : () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Foto Profil
                          Center(
                            child: Column(
                              children: [
                                CircleAvatar(
                                  radius: 40,
                                  backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                                  backgroundImage: (previewUrl.isNotEmpty && !previewUrl.startsWith('data:image'))
                                      ? NetworkImage(previewUrl)
                                      : null,
                                  child: (previewUrl.isEmpty || previewUrl.startsWith('data:image'))
                                      ? const Icon(Icons.person_rounded, size: 40, color: AppColors.primary)
                                      : null,
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: isUploading ? null : () => pickAndUploadPhoto(ImageSource.gallery),
                                      icon: isUploading
                                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                          : const Icon(Icons.photo_library_outlined, size: 16),
                                      label: Text(isUploading ? 'Mengunggah...' : 'Galeri', style: const TextStyle(fontSize: 12)),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: isUploading ? null : () => pickAndUploadPhoto(ImageSource.camera),
                                      icon: const Icon(Icons.camera_alt_outlined, size: 16),
                                      label: const Text('Kamera', style: TextStyle(fontSize: 12)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFFBEB),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFFDE68A)),
                            ),
                            child: Text(
                              'Data resmi seperti Nama, NIK, NIS, NISN, dan Tanggal Lahir dikunci oleh Admin Sekolah.',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11, color: const Color(0xFF92400E)),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: 'No. HP / WhatsApp',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              labelText: 'Email Aktif',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey('rel_$selectedReligion'),
                                  initialValue: selectedReligion,
                                  decoration: InputDecoration(
                                    labelText: 'Agama',
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  items: _religions
                                      .map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 13))))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setModalState(() => selectedReligion = v);
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey('bld_$selectedBlood'),
                                  initialValue: selectedBlood,
                                  decoration: InputDecoration(
                                    labelText: 'Gol. Darah',
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  items: _bloodTypes
                                      .map((b) => DropdownMenuItem(value: b, child: Text(b, style: const TextStyle(fontSize: 13))))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setModalState(() => selectedBlood = v);
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: schoolOriginCtrl,
                            decoration: InputDecoration(
                              labelText: 'Asal Sekolah (SMP/MTs)',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: addressCtrl,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: 'Alamat Lengkap',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: (isSaving || isUploading) ? null : () => Navigator.pop(ctx),
                            child: const Text('Batal'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: (isSaving || isUploading) ? null : submitEdit,
                            child: isSaving
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Text('Simpan', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 122,
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
          const Text(': ', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Expanded(
            child: Text(
              value.isNotEmpty ? value : '-',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard(String title, IconData icon, Color color, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.bold,
                  fontSize: 14.5,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final student = _profileData?['student'] as Map<String, dynamic>?;
    final cls = _profileData?['class'] as Map<String, dynamic>?;
    final homeroom = _profileData?['homeroom'] as Map<String, dynamic>?;
    final parent = _profileData?['parent'] as Map<String, dynamic>?;
    final academicYear = _profileData?['academic_year']?.toString() ?? 'Tahun Ajaran Aktif';

    final name = student?['name']?.toString() ?? _user?.name ?? 'Siswa';
    final photoUrl = ApiEndpoints.resolveMediaUrl(student?['photo']?.toString() ?? _user?.photo);
    final className = cls?['name']?.toString() ?? _user?.className ?? '-';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Data Diri Siswa',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          if (student != null)
            IconButton(
              tooltip: 'Edit Data Diri',
              onPressed: _showEditProfileDialog,
              icon: const Icon(Icons.edit_rounded, color: Colors.white),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchProfile,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Column(
                          children: [
                            Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger)),
                            const SizedBox(height: 10),
                            ElevatedButton(onPressed: _fetchProfile, child: const Text('Coba Lagi')),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Hero Card Identitas
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [AppColors.primaryDark, AppColors.primary],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 34,
                                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                                  backgroundImage: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image'))
                                      ? NetworkImage(photoUrl)
                                      : null,
                                  onBackgroundImageError: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image'))
                                      ? (_, __) {}
                                      : null,
                                  child: (photoUrl.isEmpty || photoUrl.startsWith('data:image'))
                                      ? Text(
                                          name.isNotEmpty ? name[0].toUpperCase() : 'S',
                                          style: GoogleFonts.plusJakartaSans(
                                            color: Colors.white,
                                            fontSize: 26,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: GoogleFonts.plusJakartaSans(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16.5,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(alpha: 0.2),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              'Kelas $className',
                                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: AppColors.success.withValues(alpha: 0.25),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              student?['status']?.toString() ?? 'Aktif',
                                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        academicYear,
                                        style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.85), fontSize: 11.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: AppColors.primaryDark,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    onPressed: _showStudentCardDialog,
                                    icon: const Icon(Icons.badge_rounded, size: 17),
                                    label: Text(
                                      'Kartu Pelajar',
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: BorderSide(color: Colors.white.withValues(alpha: 0.55)),
                                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    onPressed: _showEditProfileDialog,
                                    icon: const Icon(Icons.edit_outlined, size: 17),
                                    label: Text(
                                      'Edit Profil',
                                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 12.5),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      _buildSectionCard(
                        'Identitas Resmi (Dapodik)',
                        Icons.badge_outlined,
                        AppColors.primary,
                        [
                          _buildInfoRow('NISN', student?['nisn']?.toString() ?? '-'),
                          _buildInfoRow('NIS / Induk', student?['nis']?.toString() ?? '-'),
                          _buildInfoRow('NIK', student?['nik']?.toString() ?? '-'),
                          _buildInfoRow('Jenis Kelamin', student?['gender']?.toString() ?? '-'),
                          _buildInfoRow(
                            'Tempat, Tgl Lahir',
                            '${student?['birth_place'] ?? '-'}, ${_formatDateId(student?['birthday']?.toString())}',
                          ),
                          _buildInfoRow('Agama', student?['religion']?.toString() ?? '-'),
                          _buildInfoRow('Golongan Darah', student?['blood_type']?.toString() ?? '-'),
                          _buildInfoRow('Asal Sekolah', student?['school_origin']?.toString() ?? '-'),
                        ],
                      ),
                      const SizedBox(height: 14),

                      _buildSectionCard(
                        'Kontak & Alamat Tinggal',
                        Icons.contact_mail_outlined,
                        const Color(0xFF0D9488),
                        [
                          _buildInfoRow('No. HP / WA', student?['phone']?.toString() ?? '-'),
                          _buildInfoRow('Email', student?['email']?.toString() ?? '-'),
                          _buildInfoRow('Alamat', student?['address']?.toString() ?? '-'),
                        ],
                      ),
                      const SizedBox(height: 14),

                      if (homeroom != null) ...[
                        _buildSectionCard(
                          'Wali Kelas Saat Ini',
                          Icons.supervisor_account_rounded,
                          const Color(0xFF2B4C7E),
                          [
                            _buildInfoRow('Nama Wali Kelas', homeroom['name']?.toString() ?? '-'),
                            _buildInfoRow('NIP', homeroom['nip']?.toString() ?? '-'),
                            _buildInfoRow('No. Telepon', homeroom['phone']?.toString() ?? '-'),
                            _buildInfoRow('Email', homeroom['email']?.toString() ?? '-'),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],

                      if (parent != null)
                        _buildSectionCard(
                          'Data Orang Tua / Wali Utama',
                          Icons.family_restroom_rounded,
                          const Color(0xFFD97706),
                          [
                            _buildInfoRow('Nama', parent['name']?.toString() ?? '-'),
                            _buildInfoRow('Telepon', parent['phone']?.toString() ?? '-'),
                            _buildInfoRow('Email', parent['email']?.toString() ?? '-'),
                            _buildInfoRow('Alamat', parent['address']?.toString() ?? '-'),
                          ],
                        ),
                      const SizedBox(height: 20),
                    ],
                  ),
      ),
    );
  }
}
