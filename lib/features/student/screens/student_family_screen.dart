import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/models/user_model.dart';

class _RelBadgeStyle {
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color border;

  const _RelBadgeStyle({
    required this.icon,
    required this.fg,
    required this.bg,
    required this.border,
  });
}

class StudentFamilyScreen extends StatefulWidget {
  const StudentFamilyScreen({super.key});

  @override
  State<StudentFamilyScreen> createState() => _StudentFamilyScreenState();
}

class _StudentFamilyScreenState extends State<StudentFamilyScreen> {
  // Daftar opsi persis sama dengan NextSiak/src/app/(dashboard)/student/family/page.tsx
  static const List<String> _relationshipOptions = [
    'Ayah Kandung',
    'Ayah Tiri',
    'Ayah Angkat',
    'Ibu Kandung',
    'Ibu Tiri',
    'Ibu Angkat',
    'Wali',
    'Kakak',
    'Adik',
    'Lainnya',
  ];

  static const List<Map<String, String>> _lifeStatusOptions = [
    {'value': 'Hidup', 'label': 'Masih Hidup'},
    {'value': 'Meninggal', 'label': 'Sudah Meninggal'},
  ];

  static const List<Map<String, String>> _educationOptions = [
    {'value': '', 'label': 'Pilih Pendidikan Terakhir'},
    {'value': 'Tidak Sekolah', 'label': 'Tidak Sekolah'},
    {'value': 'SD / Sederajat', 'label': 'SD / Sederajat'},
    {'value': 'SMP / Sederajat', 'label': 'SMP / Sederajat'},
    {'value': 'SMA / SMK / Sederajat', 'label': 'SMA / SMK / Sederajat'},
    {'value': 'D1 / D2 / D3', 'label': 'D1 / D2 / D3'},
    {'value': 'D4 / S1', 'label': 'D4 / S1 (Sarjana)'},
    {'value': 'S2', 'label': 'S2 (Magister)'},
    {'value': 'S3', 'label': 'S3 (Doktor)'},
  ];

  static const List<Map<String, String>> _incomeOptions = [
    {'value': '', 'label': 'Pilih Rentang Penghasilan'},
    {'value': 'Tidak Berpenghasilan', 'label': 'Tidak Berpenghasilan'},
    {'value': '< Rp 1.000.000', 'label': '< Rp 1.000.000'},
    {'value': 'Rp 1.000.000 - Rp 2.500.000', 'label': 'Rp 1.000.000 - Rp 2.500.000'},
    {'value': 'Rp 2.500.000 - Rp 5.000.000', 'label': 'Rp 2.500.000 - Rp 5.000.000'},
    {'value': 'Rp 5.000.000 - Rp 10.000.000', 'label': 'Rp 5.000.000 - Rp 10.000.000'},
    {'value': '> Rp 10.000.000', 'label': '> Rp 10.000.000'},
  ];

  UserModel? _user;
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _members = [];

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
    await _fetchFamily();
  }

  Future<void> _fetchFamily() async {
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
      final res = await ApiService.get(ApiEndpoints.studentFamilyList(_user!.id));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true) {
          final list = (decoded['data'] is List)
              ? (decoded['data'] as List).whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          if (mounted) setState(() => _members = list);
        } else {
          if (mounted) {
            setState(() => _errorMessage = decoded['error']?.toString() ?? 'Gagal memuat data keluarga.');
          }
        }
      } else {
        if (mounted) {
          setState(() => _errorMessage = 'Gagal memuat data keluarga (Status: ${res.statusCode}).');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Gagal menghubungi server ($e).');
    } finally {
      if (mounted) setState(() => _isLoading = false);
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

  _RelBadgeStyle _getRelationshipBadge(String rel) {
    switch (rel) {
      case 'Ayah Kandung':
        return const _RelBadgeStyle(
          icon: Icons.man_rounded,
          fg: Color(0xFF1B3B6F),
          bg: Color(0xFFEFF6FF),
          border: Color(0xFFBFDBFE),
        );
      case 'Ayah Tiri':
        return const _RelBadgeStyle(
          icon: Icons.man_rounded,
          fg: Color(0xFF0369A1),
          bg: Color(0xFFF0F9FF),
          border: Color(0xFFBAE6FD),
        );
      case 'Ayah Angkat':
        return const _RelBadgeStyle(
          icon: Icons.man_rounded,
          fg: Color(0xFF0E7490),
          bg: Color(0xFFECFEFF),
          border: Color(0xFFA5F3FC),
        );
      case 'Ibu Kandung':
        return const _RelBadgeStyle(
          icon: Icons.woman_rounded,
          fg: Color(0xFFBE185D),
          bg: Color(0xFFFDF2F8),
          border: Color(0xFFFBCFE8),
        );
      case 'Ibu Tiri':
        return const _RelBadgeStyle(
          icon: Icons.woman_rounded,
          fg: Color(0xFFBE123C),
          bg: Color(0xFFFFF1F2),
          border: Color(0xFFFECDD3),
        );
      case 'Ibu Angkat':
        return const _RelBadgeStyle(
          icon: Icons.woman_rounded,
          fg: Color(0xFFA21CAF),
          bg: Color(0xFFFDF4FF),
          border: Color(0xFFF5D0FE),
        );
      case 'Wali':
        return const _RelBadgeStyle(
          icon: Icons.shield_outlined,
          fg: Color(0xFF7E22CE),
          bg: Color(0xFFFAF5FF),
          border: Color(0xFFD3DCEB),
        );
      case 'Kakak':
        return const _RelBadgeStyle(
          icon: Icons.groups_rounded,
          fg: Color(0xFF1A2B4C),
          bg: Color(0xFFEEF2F8),
          border: Color(0xFFD3DCEB),
        );
      case 'Adik':
        return const _RelBadgeStyle(
          icon: Icons.groups_rounded,
          fg: Color(0xFF0F766E),
          bg: Color(0xFFF0FDFA),
          border: Color(0xFF99F6E4),
        );
      default:
        return const _RelBadgeStyle(
          icon: Icons.people_outline_rounded,
          fg: Color(0xFF374151),
          bg: Color(0xFFF3F4F6),
          border: Color(0xFFE5E7EB),
        );
    }
  }

  String _normalizeLifeStatus(String? raw) {
    final s = (raw ?? 'Hidup').trim().toLowerCase();
    if (s.contains('meninggal') || s.contains('almarhum')) return 'Meninggal';
    return 'Hidup';
  }

  Future<void> _showFamilyFormDialog({Map<String, dynamic>? existing}) async {
    if (_user == null) return;
    final isEdit = existing != null;

    // 1. Hubungan & Status (urutan #1 di Web)
    String relationship = existing?['relationship']?.toString().trim() ?? 'Ayah Kandung';
    if (!_relationshipOptions.contains(relationship)) {
      relationship = relationship == 'Ayah'
          ? 'Ayah Kandung'
          : relationship == 'Ibu'
              ? 'Ibu Kandung'
              : 'Lainnya';
    }
    String lifeStatus = _normalizeLifeStatus(existing?['life_status']?.toString());

    // 2. Nama Lengkap
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');

    // 3. Tanggal Lahir & Pendidikan Terakhir
    final birthDateCtrl = TextEditingController(
      text: (existing?['birth_date']?.toString() ?? '').split('T').first,
    );
    String education = existing?['education']?.toString().trim() ?? '';
    final validEduValues = _educationOptions.map((e) => e['value']!).toList();
    if (!validEduValues.contains(education)) education = '';

    // 4. Pekerjaan & Penghasilan per Bulan
    final occupationCtrl = TextEditingController(text: existing?['occupation']?.toString() ?? '');
    String income = existing?['income']?.toString().trim() ?? '';
    final validIncomeValues = _incomeOptions.map((e) => e['value']!).toList();
    if (!validIncomeValues.contains(income)) income = '';

    // 5. Nomor WhatsApp / HP & Alamat Domisili
    final phoneCtrl = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final addressCtrl = TextEditingController(text: existing?['address']?.toString() ?? '');

    bool isSubmitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> pickBirthDate() async {
            final picked = await showDatePicker(
              context: ctx,
              initialDate: DateTime.tryParse(birthDateCtrl.text) ?? DateTime(1980, 1, 1),
              firstDate: DateTime(1920),
              lastDate: DateTime.now(),
            );
            if (picked != null) {
              final mm = picked.month.toString().padLeft(2, '0');
              final dd = picked.day.toString().padLeft(2, '0');
              setModalState(() => birthDateCtrl.text = '${picked.year}-$mm-$dd');
            }
          }

          Future<void> submit() async {
            if (nameCtrl.text.trim().isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  backgroundColor: AppColors.warning,
                  content: Text('Silakan masukkan nama lengkap anggota keluarga.'),
                ),
              );
              return;
            }
            setModalState(() => isSubmitting = true);
            try {
              final payload = {
                'student_id': int.tryParse(_user!.id) ?? _user!.id,
                'name': nameCtrl.text.trim(),
                'relationship': relationship,
                'birth_date': birthDateCtrl.text.trim(),
                'education': education,
                'occupation': occupationCtrl.text.trim(),
                'income': income,
                'phone': phoneCtrl.text.trim(),
                'address': addressCtrl.text.trim(),
                'life_status': lifeStatus,
              };

              final res = isEdit
                  ? await ApiService.put(
                      ApiEndpoints.studentFamilyById(int.parse('${existing['id']}')),
                      payload,
                    )
                  : await ApiService.post(ApiEndpoints.studentFamilyCreate, payload);

              final decoded = jsonDecode(res.body);
              if (res.statusCode >= 200 && res.statusCode < 300 && decoded['success'] == true) {
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: AppColors.success,
                      content: Text(
                        decoded['message']?.toString() ??
                            (isEdit
                                ? 'Data anggota keluarga berhasil diperbarui.'
                                : 'Data anggota keluarga berhasil disimpan.'),
                      ),
                    ),
                  );
                }
                await _fetchFamily();
              } else {
                throw Exception(decoded['error'] ?? 'Gagal menyimpan data keluarga.');
              }
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal menyimpan: $e')),
                );
              }
            } finally {
              if (ctx.mounted) setModalState(() => isSubmitting = false);
            }
          }

          InputDecoration fieldDeco(String hint, {Widget? suffixIcon}) {
            return InputDecoration(
              hintText: hint,
              hintStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted),
              suffixIcon: suffixIcon,
              filled: true,
              fillColor: Colors.white,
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
                borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
              ),
            );
          }

          Widget fieldLabel(String text, {bool required = false}) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: RichText(
                text: TextSpan(
                  text: text,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                  children: required
                      ? const [
                          TextSpan(
                            text: ' *',
                            style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold),
                          ),
                        ]
                      : const [],
                ),
              ),
            );
          }

          return Dialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 500,
                maxHeight: MediaQuery.of(ctx).size.height * 0.88,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Header Modal (persis gaya Web)
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(bottom: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            isEdit ? Icons.edit_note_rounded : Icons.person_add_alt_1_rounded,
                            color: AppColors.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEdit ? 'Edit Data Anggota Keluarga' : 'Tambah Anggota Keluarga',
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14.5,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                isEdit
                                    ? 'Memperbarui data: ${existing['name'] ?? 'Keluarga'}'
                                    : 'Lengkapi formulir identitas orang tua atau wali siswa',
                                style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),

                  // Body Form (Urutan 100% Sama Seperti Web NextSiak)
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Hubungan Keluarga & Status (2 kolom berdampingan seperti Web)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    fieldLabel('Hubungan Keluarga', required: true),
                                    DropdownButtonFormField<String>(
                                      key: ValueKey('rel_$relationship'),
                                      initialValue: relationship,
                                      isExpanded: true,
                                      decoration: fieldDeco('Pilih hubungan'),
                                      items: _relationshipOptions
                                          .map((r) => DropdownMenuItem(
                                                value: r,
                                                child: Text(
                                                  r,
                                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ))
                                          .toList(),
                                      onChanged: (v) {
                                        if (v != null) setModalState(() => relationship = v);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    fieldLabel('Status', required: true),
                                    DropdownButtonFormField<String>(
                                      key: ValueKey('life_$lifeStatus'),
                                      initialValue: lifeStatus,
                                      isExpanded: true,
                                      decoration: fieldDeco('Pilih status'),
                                      items: _lifeStatusOptions
                                          .map((opt) => DropdownMenuItem(
                                                value: opt['value'],
                                                child: Text(
                                                  opt['label']!,
                                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.w600),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ))
                                          .toList(),
                                      onChanged: (v) {
                                        if (v != null) setModalState(() => lifeStatus = v);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // 2. Nama Lengkap *
                          fieldLabel('Nama Lengkap', required: true),
                          TextField(
                            controller: nameCtrl,
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600),
                            decoration: fieldDeco('Masukkan nama lengkap'),
                          ),
                          const SizedBox(height: 12),

                          // 3. Tanggal Lahir
                          fieldLabel('Tanggal Lahir'),
                          TextField(
                            controller: birthDateCtrl,
                            readOnly: true,
                            onTap: pickBirthDate,
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                            decoration: fieldDeco(
                              'Pilih tanggal lahir (YYYY-MM-DD)',
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (birthDateCtrl.text.isNotEmpty)
                                    IconButton(
                                      icon: const Icon(Icons.clear_rounded, size: 16, color: AppColors.textMuted),
                                      onPressed: () => setModalState(() => birthDateCtrl.clear()),
                                    ),
                                  const Padding(
                                    padding: EdgeInsets.only(right: 10),
                                    child: Icon(Icons.calendar_today_rounded, size: 17, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // 4. Pendidikan Terakhir (Dropdown persis Web)
                          fieldLabel('Pendidikan Terakhir'),
                          DropdownButtonFormField<String>(
                            key: ValueKey('edu_$education'),
                            initialValue: education,
                            isExpanded: true,
                            decoration: fieldDeco('Pilih Pendidikan Terakhir'),
                            items: _educationOptions
                                .map((opt) => DropdownMenuItem(
                                      value: opt['value'],
                                      child: Text(
                                        opt['label']!,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12.5,
                                          color: opt['value']!.isEmpty ? AppColors.textMuted : AppColors.textPrimary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setModalState(() => education = v);
                            },
                          ),
                          const SizedBox(height: 12),

                          // 5. Pekerjaan
                          fieldLabel('Pekerjaan'),
                          TextField(
                            controller: occupationCtrl,
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                            decoration: fieldDeco('Contoh: Wiraswasta / PNS / Petani'),
                          ),
                          const SizedBox(height: 12),

                          // 6. Penghasilan per Bulan (Dropdown persis Web)
                          fieldLabel('Penghasilan per Bulan'),
                          DropdownButtonFormField<String>(
                            key: ValueKey('inc_$income'),
                            initialValue: income,
                            isExpanded: true,
                            decoration: fieldDeco('Pilih Rentang Penghasilan'),
                            items: _incomeOptions
                                .map((opt) => DropdownMenuItem(
                                      value: opt['value'],
                                      child: Text(
                                        opt['label']!,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12.5,
                                          color: opt['value']!.isEmpty ? AppColors.textMuted : AppColors.textPrimary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setModalState(() => income = v);
                            },
                          ),
                          const SizedBox(height: 12),

                          // 7. Nomor WhatsApp / HP
                          fieldLabel('Nomor WhatsApp / HP'),
                          TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+]'))],
                            style: GoogleFonts.jetBrainsMono(fontSize: 12.5),
                            decoration: fieldDeco('Contoh: 081234567890'),
                          ),
                          const SizedBox(height: 12),

                          // 8. Alamat Domisili / Tempat Tinggal
                          fieldLabel('Alamat Domisili / Tempat Tinggal'),
                          TextField(
                            controller: addressCtrl,
                            maxLines: 2,
                            style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
                            decoration: fieldDeco('Alamat lengkap tempat tinggal saat ini...'),
                          ),
                          const SizedBox(height: 12),

                          // 9. Catatan Privasi & Kebijakan (persis Web)
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFDBEAFE)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF1B3B6F)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Ketentuan Data Keluarga:',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: const Color(0xFF1A2B4C),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Data ini digunakan pihak sekolah untuk keperluan koordinasi bimbingan, administrasi rapor, serta kontak darurat.',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 10.8,
                                          color: const Color(0xFF1A2B4C),
                                          height: 1.35,
                                        ),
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
                  ),

                  // Footer Modal (persis Web)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF3F5F9),
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textPrimary,
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                            onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                            child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                            onPressed: isSubmitting ? null : submit,
                            icon: isSubmitting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : const Icon(Icons.check_rounded, size: 17),
                            label: Text(
                              isSubmitting
                                  ? 'Menyimpan...'
                                  : (isEdit ? 'Simpan Perubahan' : 'Simpan Anggota'),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                            ),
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

  Future<void> _confirmDelete(Map<String, dynamic> member) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Hapus Anggota Keluarga?'),
        content: Text('Apakah Anda yakin ingin menghapus data ${member['name']} (${member['relationship']})?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Hapus'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    try {
      final res = await ApiService.delete(ApiEndpoints.studentFamilyById(int.parse('${member['id']}')));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded['success'] == true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: AppColors.success, content: Text('Data anggota keluarga berhasil dihapus.')),
          );
        }
        await _fetchFamily();
      } else {
        throw Exception(decoded['error'] ?? 'Gagal menghapus data.');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal: $e')),
        );
      }
    }
  }

  Widget _buildAttrRow({
    required IconData icon,
    required String label,
    required String value,
    Color? valueColor,
    bool monospace = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.textMuted),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value.isNotEmpty ? value : '-',
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: monospace
                  ? GoogleFonts.jetBrainsMono(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: valueColor ?? AppColors.textPrimary,
                    )
                  : GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: valueColor ?? AppColors.textPrimary,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFamilyCard(Map<String, dynamic> m) {
    final rel = m['relationship']?.toString().trim() ?? 'Lainnya';
    final badge = _getRelationshipBadge(rel);
    final lifeRaw = _normalizeLifeStatus(m['life_status']?.toString());
    final isAlive = lifeRaw == 'Hidup';
    final occupation = m['occupation']?.toString().trim() ?? '';
    final address = m['address']?.toString().trim() ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Aksen garis atas status Hidup / Meninggal (persis Web)
          Container(
            height: 4.5,
            width: double.infinity,
            color: isAlive ? const Color(0xFF10B981) : const Color(0xFF9CA3AF),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Bar: Badge Hubungan & Status Hidup/Meninggal
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: badge.bg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: badge.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(badge.icon, size: 13, color: badge.fg),
                          const SizedBox(width: 5),
                          Text(
                            rel,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: badge.fg,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: isAlive ? const Color(0xFFECFDF5) : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isAlive ? const Color(0xFFA7F3D0) : const Color(0xFFD1D5DB),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.monitor_heart_outlined,
                            size: 12,
                            color: isAlive ? const Color(0xFF047857) : const Color(0xFF4B5563),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            lifeRaw,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isAlive ? const Color(0xFF047857) : const Color(0xFF4B5563),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Nama Anggota & Pekerjaan Ringkas
                Text(
                  m['name']?.toString() ?? '-',
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  occupation.isNotEmpty ? occupation : 'Tidak bekerja / Belum diisi',
                  style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 6),

                // Rincian Atribut (Urutan persis Web)
                _buildAttrRow(
                  icon: Icons.calendar_today_outlined,
                  label: 'Tanggal Lahir',
                  value: _formatDateIndo(m['birth_date']?.toString()),
                ),
                _buildAttrRow(
                  icon: Icons.school_outlined,
                  label: 'Pendidikan',
                  value: m['education']?.toString() ?? '-',
                ),
                _buildAttrRow(
                  icon: Icons.work_outline_rounded,
                  label: 'Pekerjaan',
                  value: occupation.isNotEmpty ? occupation : '-',
                ),
                _buildAttrRow(
                  icon: Icons.payments_outlined,
                  label: 'Penghasilan',
                  value: m['income']?.toString() ?? '-',
                  valueColor: const Color(0xFF047857),
                ),
                _buildAttrRow(
                  icon: Icons.phone_outlined,
                  label: 'No. HP',
                  value: m['phone']?.toString() ?? '-',
                  monospace: true,
                ),

                if (address.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  const Divider(height: 1, color: AppColors.border),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 13.5, color: AppColors.textMuted),
                      const SizedBox(width: 4),
                      Text(
                        'Alamat:',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    address,
                    style: GoogleFonts.plusJakartaSans(fontSize: 11.8, color: AppColors.textPrimary, height: 1.35),
                  ),
                ],

                // Footer Kartu: Edit & Hapus (persis Web)
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _showFamilyFormDialog(existing: m),
                      icon: const Icon(Icons.edit_outlined, size: 15, color: AppColors.primary),
                      label: const Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: BorderSide(color: AppColors.danger.withValues(alpha: 0.35)),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _confirmDelete(m),
                      icon: const Icon(Icons.delete_outline_rounded, size: 15),
                      label: const Text('Hapus', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Data Keluarga Siswa',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: _fetchFamily,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchFamily,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Hero Banner Data Keluarga (persis Web)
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
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(Icons.groups_rounded, color: AppColors.primary, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Data Keluarga Siswa',
                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 15.5, color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Kelola data orang tua (Ayah & Ibu), wali, atau anggota keluarga lainnya secara mandiri',
                              style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _showFamilyFormDialog(),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                      label: const Text('Tambah Anggota Keluarga', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Column(
                  children: [
                    Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    ElevatedButton(onPressed: _fetchFamily, child: const Text('Coba Lagi')),
                  ],
                ),
              ),
            ] else if (_isLoading) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: Center(child: CircularProgressIndicator()),
              ),
            ] else if (_members.isEmpty) ...[
              Container(
                padding: const EdgeInsets.all(26),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.groups_rounded, size: 34, color: AppColors.primary),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Belum Ada Data Keluarga yang Tercatat',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Anda belum menambahkan data keluarga (Ayah, Ibu, Wali, atau Saudara). Tekan tombol di bawah untuk mulai melengkapi data keluarga Anda.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _showFamilyFormDialog(),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                      label: const Text('Tambah Data Sekarang', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                    ),
                  ],
                ),
              ),
            ] else ...[
              ..._members.map(_buildFamilyCard),
            ],
          ],
        ),
      ),
    );
  }
}
