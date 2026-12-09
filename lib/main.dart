import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/constants/api_endpoints.dart';
import 'core/constants/app_colors.dart';
import 'core/services/storage_service.dart';
import 'core/services/system_settings_service.dart';
import 'core/services/teacher_schedule_notification_service.dart';
import 'features/auth/screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (ApiEndpoints.allowManualServerConfig) {
    final savedUrl = await StorageService.getServerUrl();
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      ApiEndpoints.setBaseUrl(savedUrl);
    }
    final savedCbtUrl = await StorageService.getCbtServerUrl();
    if (savedCbtUrl != null && savedCbtUrl.trim().isNotEmpty) {
      ApiEndpoints.setCbtBaseUrl(savedCbtUrl);
    }
  }
  await SystemSettingsService.loadCached();
  await TeacherScheduleNotificationService.initialize();
  runApp(const SiakMobileApp());
}

class SiakMobileApp extends StatelessWidget {
  const SiakMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SystemBranding>(
      valueListenable: SystemSettingsService.brandingNotifier,
      builder: (context, branding, _) {
        return MaterialApp(
          title: branding.systemName,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              primary: AppColors.primary,
              secondary: AppColors.accent,
              surface: Colors.white,
            ),
            fontFamily: GoogleFonts.plusJakartaSans().fontFamily,
            scaffoldBackgroundColor: AppColors.background,
            appBarTheme: const AppBarTheme(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
          ),
          home: const SplashScreen(),
        );
      },
    );
  }
}
