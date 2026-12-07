import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/system_settings_service.dart';
import '../models/user_model.dart';
import 'login_screen.dart';
import '../../cbt/screens/cbt_home_screen.dart';
import '../../student/screens/student_main_nav.dart';
import '../../teacher/screens/teacher_main_nav.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    // Muat custom URL SIAK & CBT jika ada
    final savedUrl = await StorageService.getServerUrl();
    if (savedUrl != null && savedUrl.isNotEmpty) {
      ApiEndpoints.setBaseUrl(savedUrl);
    }
    final savedCbtUrl = await StorageService.getCbtServerUrl();
    if (savedCbtUrl != null && savedCbtUrl.isNotEmpty) {
      ApiEndpoints.setCbtBaseUrl(savedCbtUrl);
    }

    // ZERO-SIAK-LOAD: Jika siswa sedang dalam sesi Ujian CBT Langsung,
    // langsung arahkan ke CbtHomeScreen TANPA menyentuh server SIAK sama sekali.
    final isDirectCbt = await StorageService.isCbtDirectMode();
    final cbtToken = await StorageService.getCbtToken();
    if (isDirectCbt && cbtToken != null && cbtToken.isNotEmpty) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const CbtHomeScreen(isDirectCbtMode: true),
        ),
      );
      return;
    }

    // ZERO-SIAK-LOAD (Siswa sudah login SIAK):
    // Langsung tampilkan Portal Kartu Modul dari cache lokal HP (0 request ke server SIAK!).
    // Server masing-masing modul baru dipanggil ketika siswa mengklik kartu modulnya.
    final isLoggedIn = await StorageService.isLoggedIn();
    if (isLoggedIn) {
      final userData = await StorageService.getUser();
      if (userData != null) {
        final user = UserModel.fromJson(userData);
        if (!user.isTeacher) {
          await Future.delayed(const Duration(milliseconds: 450));
          if (!mounted) return;
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const StudentMainNav()),
          );
          return;
        }
        // Khusus Guru: sinkronkan branding secara paralel
        await Future.wait([
          SystemSettingsService.fetchAndSync(timeout: const Duration(seconds: 3)),
          Future.delayed(const Duration(milliseconds: 900)),
        ]);
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const TeacherMainNav()),
        );
        return;
      }
    }

    // Belum login: sinkronkan branding singkat lalu buka halaman login
    await Future.wait([
      SystemSettingsService.fetchAndSync(timeout: const Duration(seconds: 2)),
      Future.delayed(const Duration(milliseconds: 800)),
    ]);

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SystemBranding>(
      valueListenable: SystemSettingsService.brandingNotifier,
      builder: (context, branding, _) {
        final subtitle = branding.institutionName.isNotEmpty
            ? branding.institutionName
            : branding.systemTagline;
        return Scaffold(
          backgroundColor: AppColors.primary,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SystemLogoBox(
                    branding: branding,
                    size: 98,
                    padding: 14,
                    borderRadius: 26,
                    backgroundColor: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    branding.systemName,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 44),
                  const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
