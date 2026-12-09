import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/system_settings_service.dart';
import '../models/user_model.dart';
import '../../student/screens/student_main_nav.dart';
import '../../teacher/screens/teacher_main_nav.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _apiUrlController = TextEditingController();
  final _cbtApiUrlController = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  bool _isTestingConnection = false;
  String? _errorMessage;
  String? _connectionStatus;
  bool _connectionOk = false;

  @override
  void initState() {
    super.initState();
    _loadSavedApiUrl();
  }

  Future<void> _loadSavedApiUrl() async {
    if (ApiEndpoints.allowManualServerConfig) {
      final savedUrl = await StorageService.getServerUrl();
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        ApiEndpoints.setBaseUrl(savedUrl);
      }
      final savedCbtUrl = await StorageService.getCbtServerUrl();
      if (savedCbtUrl != null && savedCbtUrl.trim().isNotEmpty) {
        ApiEndpoints.setCbtBaseUrl(savedCbtUrl);
      }
      if (mounted) {
        setState(() {
          _apiUrlController.text = ApiEndpoints.baseUrl;
          _cbtApiUrlController.text = ApiEndpoints.cbtBaseUrl;
        });
      }
    }
    // Muat logo & nama sistem terbaru dari pengaturan SIAK Web
    await SystemSettingsService.fetchAndSync();
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    _apiUrlController.dispose();
    _cbtApiUrlController.dispose();
    super.dispose();
  }

  Future<String> _applyAndSaveSiakUrl() async {
    final raw = _apiUrlController.text.trim();
    if (raw.isNotEmpty) {
      ApiEndpoints.setBaseUrl(raw);
      await StorageService.saveServerUrl(ApiEndpoints.baseUrl);
      if (mounted && _apiUrlController.text != ApiEndpoints.baseUrl) {
        _apiUrlController.text = ApiEndpoints.baseUrl;
      }
    }
    return ApiEndpoints.baseUrl;
  }

  Future<String> _applyAndSaveCbtUrl() async {
    final rawCbt = _cbtApiUrlController.text.trim();
    if (rawCbt.isNotEmpty) {
      ApiEndpoints.setCbtBaseUrl(rawCbt);
      await StorageService.saveCbtServerUrl(ApiEndpoints.cbtBaseUrl);
      if (mounted && _cbtApiUrlController.text != ApiEndpoints.cbtBaseUrl) {
        _cbtApiUrlController.text = ApiEndpoints.cbtBaseUrl;
      }
    } else {
      final siakUri = Uri.tryParse(_apiUrlController.text.trim());
      if (siakUri != null && siakUri.host.isNotEmpty) {
        final derived = '${siakUri.scheme.isNotEmpty ? siakUri.scheme : 'http'}://${siakUri.host}:5005';
        ApiEndpoints.setCbtBaseUrl(derived, markCustom: false);
        await StorageService.saveCbtServerUrl(ApiEndpoints.cbtBaseUrl);
        if (mounted) {
          _cbtApiUrlController.text = ApiEndpoints.cbtBaseUrl;
        }
      }
    }
    return ApiEndpoints.cbtBaseUrl;
  }

  Future<void> _handleSaveApiUrl() async {
    final siakRaw = _apiUrlController.text.trim();
    if (siakRaw.isEmpty) {
      setState(() {
        _connectionOk = false;
        _connectionStatus = 'Alamat Server SIAK tidak boleh kosong.';
      });
      return;
    }

    final savedSiak = await _applyAndSaveSiakUrl();
    final savedCbt = await _applyAndSaveCbtUrl();
    await SystemSettingsService.fetchAndSync();
    if (!mounted) return;
    final msg = 'Server disimpan • SIAK: $savedSiak | CBT: $savedCbt';
    setState(() {
      _connectionOk = true;
      _connectionStatus = msg;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.success,
        content: Text(msg),
      ),
    );
  }

  Future<void> _handleTestConnection() async {
    final url = _apiUrlController.text.trim();
    if (url.isEmpty) {
      setState(() {
        _connectionOk = false;
        _connectionStatus = 'Masukkan alamat API Server SIAK terlebih dahulu.';
      });
      return;
    }

    final savedSiak = await _applyAndSaveSiakUrl();
    final savedCbt = await _applyAndSaveCbtUrl();
    setState(() {
      _isTestingConnection = true;
      _connectionStatus = null;
    });

    try {
      final results = await Future.wait<http.Response?>([
        http
            .get(Uri.parse('$savedSiak/api/auth/me'))
            .timeout(const Duration(seconds: 6))
            .then<http.Response?>((r) => r)
            .catchError((_) => null),
        http
            .get(Uri.parse(ApiEndpoints.cbtHealth))
            .timeout(const Duration(seconds: 5))
            .then<http.Response?>((r) => r)
            .catchError((_) => null),
      ]);

      final siakRes = results[0];
      final cbtRes = results[1];

      if (!mounted) return;
      final siakOk = siakRes != null && siakRes.statusCode < 500;
      final cbtOk = cbtRes != null && cbtRes.statusCode < 500;

      if (siakOk) {
        await SystemSettingsService.fetchAndSync();
        if (!mounted) return;
        setState(() {
          _connectionOk = true;
          _connectionStatus = cbtOk
              ? 'SIAK ($savedSiak) & CBT ($savedCbt) keduanya aktif dan terhubung.'
              : 'SIAK ($savedSiak) terhubung. Server CBT ($savedCbt) belum merespons.';
        });
      } else {
        setState(() {
          _connectionOk = false;
          _connectionStatus = 'Gagal menjangkau Server SIAK ($savedSiak). Pastikan Wi-Fi sama dan Firewall port 5000 & 5005 terbuka.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isTestingConnection = false);
      }
    }
  }

  Future<void> _handleLogin() async {
    final identifier = _identifierController.text.trim();
    final password = _passwordController.text.trim();

    if (identifier.isEmpty || password.isEmpty) {
      setState(() {
        _errorMessage = 'Harap isi username dan kata sandi Anda.';
      });
      return;
    }

    if (ApiEndpoints.allowManualServerConfig) {
      await _applyAndSaveSiakUrl();
      await _applyAndSaveCbtUrl();
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await ApiService.post(
        ApiEndpoints.login,
        {
          'identifier': identifier,
          'password': password,
          'user_type': 'all', // Otomatis deteksi peran (Siswa atau Guru)
        },
      ).timeout(const Duration(seconds: 12));

      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['access_token'] != null) {
        final token = data['access_token'];
        final userData = data['user'] ?? {};
        final user = UserModel.fromJson(userData);

        await StorageService.saveAuth(token, user.toJson());

        if (!mounted) return;

        final role = user.role.toLowerCase();
        if (role == 'teacher' || role == 'guru' || role == 'staff') {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const TeacherMainNav()),
          );
        } else {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const StudentMainNav()),
          );
        }
      } else {
        setState(() {
          _errorMessage = data['detail'] ?? data['error'] ?? data['message'] ?? 'Login gagal. Periksa kembali identitas dan kata sandi.';
        });
      }
    } on TimeoutException {
      setState(() {
        _errorMessage = 'Koneksi ke ${ApiEndpoints.baseUrl} kehabisan waktu. Periksa alamat API, Wi-Fi, atau Firewall.';
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal terhubung ke server ${ApiEndpoints.baseUrl} ($e).';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Header Logo & Nama Sistem (Sinkron dengan Pengaturan SIAK Web)
                ValueListenableBuilder<SystemBranding>(
                  valueListenable: SystemSettingsService.brandingNotifier,
                  builder: (context, branding, _) {
                    return Column(
                      children: [
                        SystemLogoBox(
                          branding: branding,
                          size: 86,
                          padding: 12,
                          borderRadius: 22,
                          backgroundColor: Colors.white,
                          borderColor: AppColors.border,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.14),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          branding.systemName,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          branding.systemTagline,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (branding.institutionName.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
                            ),
                            child: Text(
                              branding.institutionName,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),

                // Card Form Login Terpadu
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_errorMessage != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.danger.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _errorMessage!,
                                  style: GoogleFonts.plusJakartaSans(color: AppColors.danger, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],
                      Text(
                        'Username',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _identifierController,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          hintText: 'Masukkan username',
                          prefixIcon: const Icon(Icons.person_outline_rounded, color: AppColors.textSecondary),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Kata Sandi',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          hintText: 'Masukkan kata sandi',
                          prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppColors.textSecondary),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                              color: AppColors.textSecondary,
                            ),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        onSubmitted: (_) => _handleLogin(),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed: _isLoading ? null : _handleLogin,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                                )
                              : Text(
                                  'Masuk ke Akun',
                                  style: GoogleFonts.plusJakartaSans(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (ApiEndpoints.allowManualServerConfig) ...[
                  const SizedBox(height: 16),

                  // Card Form Input Alamat API Server (hanya tampil di mode Debug/Profile, tersembunyi di build Release)
                  Container(
                  padding: const EdgeInsets.all(18),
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
                          const Icon(Icons.dns_outlined, size: 18, color: AppColors.primary),
                          const SizedBox(width: 8),
                          Text(
                            'Pengaturan Alamat Server API',
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Atur alamat Server SIAK (:5000) & Server CBT (:5005).',
                        style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textMuted),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Server SIAK Utama (Port 5000)',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _apiUrlController,
                        keyboardType: TextInputType.url,
                        style: GoogleFonts.jetBrainsMono(fontSize: 12.5),
                        decoration: InputDecoration(
                          hintText: 'http://192.168.100.18:5000',
                          prefixIcon: const Icon(Icons.link_rounded, size: 19, color: AppColors.textSecondary),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Server CBT Mandiri (Port 5005)',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1B3B6F),
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _cbtApiUrlController,
                        keyboardType: TextInputType.url,
                        style: GoogleFonts.jetBrainsMono(fontSize: 12.5),
                        decoration: InputDecoration(
                          hintText: 'http://192.168.100.18:5005',
                          prefixIcon: const Icon(Icons.quiz_outlined, size: 19, color: Color(0xFF1B3B6F)),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isTestingConnection ? null : _handleTestConnection,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primary,
                                side: const BorderSide(color: AppColors.primary),
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: _isTestingConnection
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.wifi_tethering_rounded, size: 16),
                              label: Text(
                                _isTestingConnection ? 'Menguji...' : 'Tes Koneksi',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _handleSaveApiUrl,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: const Icon(Icons.save_outlined, size: 16),
                              label: Text(
                                'Simpan API',
                                style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_connectionStatus != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: (_connectionOk ? AppColors.success : AppColors.danger).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: (_connectionOk ? AppColors.success : AppColors.danger).withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _connectionOk ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
                                size: 16,
                                color: _connectionOk ? AppColors.success : AppColors.danger,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _connectionStatus!,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    color: _connectionOk ? AppColors.success : AppColors.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ],
                const SizedBox(height: 20),
                ValueListenableBuilder<SystemBranding>(
                  valueListenable: SystemSettingsService.brandingNotifier,
                  builder: (context, branding, _) {
                    final footer = branding.copyrightText.isNotEmpty
                        ? branding.copyrightText
                        : 'Portal resmi terpadu untuk Siswa dan Guru.';
                    return Text(
                      footer,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textMuted),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
