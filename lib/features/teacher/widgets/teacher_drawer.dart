import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/screens/login_screen.dart';
import '../screens/teacher_dashboard_screen.dart';
import '../screens/teacher_profile_screen.dart';
import '../screens/teacher_academic_hub_screen.dart';
import '../screens/teacher_homeroom_screen.dart';
import '../screens/teacher_guardian_screen.dart';
import '../screens/teacher_extracurricular_screen.dart';
import '../screens/teacher_account_screen.dart';
import '../screens/counseling/teacher_counselor_classes_screen.dart';
import '../screens/counseling/teacher_counselor_attendance_screen.dart';
import '../screens/counseling/teacher_counseling_discipline_screen.dart';
import '../screens/counseling/teacher_counseling_journal_screen.dart';
import '../screens/counseling/teacher_counseling_letters_screen.dart';
import '../screens/counseling/teacher_counseling_career_screen.dart';

class TeacherDrawer extends StatelessWidget {
  final Map<String, dynamic>? user;
  final Map<String, dynamic>? dashboardData;
  final String activeRoute;
  final bool isExtraAdvisor;

  const TeacherDrawer({
    super.key,
    this.user,
    this.dashboardData,
    this.activeRoute = 'dashboard',
    this.isExtraAdvisor = false,
  });

  Future<void> _logout(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konfirmasi Keluar'),
        content: const Text('Apakah Anda yakin ingin keluar dari akun Guru ini?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await StorageService.clearAuth();
      if (!context.mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  void _navigateTo(BuildContext context, Widget screen, String routeKey) {
    Navigator.pop(context); // Tutup drawer terlebih dahulu
    if (activeRoute == routeKey) return;

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final teacher = dashboardData?['teacher'] as Map<String, dynamic>?;
    final homeroom = dashboardData?['homeroom'] as Map<String, dynamic>?;
    final counselor = dashboardData?['counselor'] as Map<String, dynamic>?;

    final name = teacher?['name'] ?? user?['name'] ?? 'Bpk/Ibu Guru';
    final nip = teacher?['nip'] ?? user?['nip'] ?? user?['identifier'] ?? '-';
    final rawPhoto = teacher?['photo']?.toString() ?? user?['photo']?.toString();
    final photoUrl = ApiEndpoints.resolveMediaUrl(rawPhoto);
    final teacherType = (teacher?['teacher_type']?.toString() ?? user?['teacher_type']?.toString() ?? 'guru_mapel').toLowerCase();
    final isCounselor = teacherType == 'guru_bk' || counselor?['is_counselor'] == true;
    final isHomeroom = homeroom?['is_homeroom'] == true || user?['is_homeroom'] == true;
    final homeroomClass = homeroom?['class_name'] ?? '';

    return Drawer(
      backgroundColor: Colors.white,
      child: Column(
        children: [
          // Drawer Header
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 50, 20, 20),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1A2B4C), Color(0xFF1B3B6F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Colors.white,
                  backgroundImage: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image'))
                      ? NetworkImage(photoUrl)
                      : null,
                  onBackgroundImageError: (photoUrl.isNotEmpty && !photoUrl.startsWith('data:image'))
                      ? (_, __) {}
                      : null,
                  child: (photoUrl.isEmpty || photoUrl.startsWith('data:image'))
                      ? Text(
                          name.isNotEmpty ? name[0].toUpperCase() : 'G',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 24, color: AppColors.primary),
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                Text(
                  name,
                  style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'NIP: $nip',
                  style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.8), fontSize: 12),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isCounselor
                        ? (isHomeroom ? 'Guru BK • Wali Kelas ($homeroomClass)' : 'Guru Bimbingan Konseling (BK)')
                        : (isHomeroom ? 'Wali Kelas ($homeroomClass)' : 'Guru Pendidik Resmi'),
                    style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),

          // Drawer Menu List
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _buildDrawerSectionHeader('MENU UTAMA'),
                _buildDrawerItem(
                  context,
                  title: 'Dashboard',
                  icon: Icons.dashboard_rounded,
                  routeKey: 'dashboard',
                  onTap: () => _navigateTo(context, const TeacherDashboardScreen(), 'dashboard'),
                ),
                _buildDrawerItem(
                  context,
                  title: 'Data Diri',
                  icon: Icons.badge_outlined,
                  routeKey: 'profile',
                  onTap: () => _navigateTo(context, const TeacherProfileScreen(), 'profile'),
                ),
                if (isCounselor) ...[
                  _buildDrawerItem(
                    context,
                    title: 'Kelas Binaan',
                    icon: Icons.groups_rounded,
                    routeKey: 'bk_classes',
                    onTap: () => _navigateTo(context, const TeacherCounselorClassesScreen(), 'bk_classes'),
                  ),
                  _buildDrawerItem(
                    context,
                    title: 'Rekap Kehadiran',
                    icon: Icons.fact_check_rounded,
                    routeKey: 'bk_attendance',
                    onTap: () => _navigateTo(context, const TeacherCounselorAttendanceScreen(), 'bk_attendance'),
                  ),
                  _buildDrawerItem(
                    context,
                    title: 'Kedisiplinan',
                    icon: Icons.gavel_rounded,
                    routeKey: 'bk_discipline',
                    onTap: () => _navigateTo(context, const TeacherCounselingDisciplineScreen(), 'bk_discipline'),
                  ),
                  _buildDrawerItem(
                    context,
                    title: 'Jurnal Konseling',
                    icon: Icons.forum_rounded,
                    routeKey: 'bk_journal',
                    onTap: () => _navigateTo(context, const TeacherCounselingJournalScreen(), 'bk_journal'),
                  ),
                  _buildDrawerItem(
                    context,
                    title: 'Kelola Surat',
                    icon: Icons.mail_outline_rounded,
                    routeKey: 'bk_letters',
                    onTap: () => _navigateTo(context, const TeacherCounselingLettersScreen(), 'bk_letters'),
                  ),
                  _buildDrawerItem(
                    context,
                    title: 'Bimbingan Karir',
                    icon: Icons.explore_rounded,
                    routeKey: 'bk_career',
                    onTap: () => _navigateTo(context, const TeacherCounselingCareerScreen(), 'bk_career'),
                  ),
                ] else
                  _buildDrawerItem(
                    context,
                    title: 'Akademik',
                    icon: Icons.school_rounded,
                    routeKey: 'academic',
                    onTap: () => _navigateTo(context, const TeacherAcademicHubScreen(), 'academic'),
                  ),
                // Menu Wali Kelas: HANYA MUNCUL JIKA BERTUGAS SEBAGAI WALI KELAS
                if (isHomeroom)
                  _buildDrawerItem(
                    context,
                    title: 'Wali Kelas',
                    icon: Icons.supervisor_account_rounded,
                    routeKey: 'homeroom',
                    badge: homeroomClass.isNotEmpty ? homeroomClass : null,
                    badgeColor: AppColors.success,
                    onTap: () => _navigateTo(context, const TeacherHomeroomScreen(), 'homeroom'),
                  ),
                _buildDrawerItem(
                  context,
                  title: 'Guru Wali',
                  icon: Icons.family_restroom_rounded,
                  routeKey: 'guardian',
                  onTap: () => _navigateTo(context, const TeacherGuardianScreen(), 'guardian'),
                ),
                if (isExtraAdvisor ||
                    dashboardData?['is_extra_advisor'] == true ||
                    user?['is_extra_advisor'] == true)
                  _buildDrawerItem(
                    context,
                    title: 'Ekstrakurikuler',
                    icon: Icons.military_tech_rounded,
                    routeKey: 'extracurricular',
                    onTap: () => _navigateTo(context, const TeacherExtracurricularScreen(), 'extracurricular'),
                  ),

                const Divider(height: 24, thickness: 1, indent: 16, endIndent: 16),
                _buildDrawerSectionHeader('PENGATURAN'),
                _buildDrawerItem(
                  context,
                  title: 'Pengaturan Akun',
                  icon: Icons.shield_outlined,
                  routeKey: 'account',
                  onTap: () => _navigateTo(context, const TeacherAccountScreen(), 'account'),
                ),
                _buildDrawerItem(
                  context,
                  title: 'Logout',
                  icon: Icons.logout_rounded,
                  routeKey: 'logout',
                  textColor: AppColors.danger,
                  iconColor: AppColors.danger,
                  onTap: () => _logout(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDrawerSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        title,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: AppColors.textMuted,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  Widget _buildDrawerItem(
    BuildContext context, {
    required String title,
    required IconData icon,
    required String routeKey,
    required VoidCallback onTap,
    String? badge,
    Color? badgeColor,
    Color? textColor,
    Color? iconColor,
  }) {
    final isSelected = activeRoute == routeKey;

    return ListTile(
      leading: Icon(
        icon,
        color: iconColor ?? (isSelected ? AppColors.primary : AppColors.textPrimary),
        size: 22,
      ),
      title: Text(
        title,
        style: GoogleFonts.plusJakartaSans(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
          fontSize: 13,
          color: textColor ?? (isSelected ? AppColors.primary : AppColors.textPrimary),
        ),
      ),
      trailing: badge != null
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (badgeColor ?? AppColors.primary).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  color: badgeColor ?? AppColors.primary,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            )
          : null,
      selected: isSelected,
      selectedTileColor: AppColors.primary.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      onTap: onTap,
    );
  }
}
