import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import 'teacher_schedule_screen.dart';
import 'teacher_journal_screen.dart';

class TeacherAcademicHubScreen extends StatefulWidget {
  const TeacherAcademicHubScreen({super.key});

  @override
  State<TeacherAcademicHubScreen> createState() => _TeacherAcademicHubScreenState();
}

class _TeacherAcademicHubScreenState extends State<TeacherAcademicHubScreen> {
  bool _isLoading = true;
  Map<String, dynamic>? _dashboardData;

  @override
  void initState() {
    super.initState();
    _fetchStats();
  }

  Future<void> _fetchStats() async {
    setState(() => _isLoading = true);
    try {
      final user = await StorageService.getUser();
      final tid = user?['id']?.toString() ?? '';
      if (tid.isNotEmpty) {
        final res = await ApiService.get(ApiEndpoints.teacherDashboardStats(tid));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data['success'] == true) {
            setState(() => _dashboardData = data);
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading academic hub stats: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _dashboardData?['stats'] as Map<String, dynamic>?;
    final totalJp = stats?['total_jp'] ?? 0;
    final totalClasses = stats?['total_classes'] ?? 0;
    final classesList = (stats?['classes_list'] as List<dynamic>?)?.join(', ') ?? '-';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(
          'Akademik & Pembelajaran',
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
        onRefresh: _fetchStats,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // Banner Akademik
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1A2B4C), Color(0xFF2B4C7E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1A2B4C).withValues(alpha: 0.3),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PORTAL AKADEMIK GURU',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 11,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Manajemen Proses KBM',
                    style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Total Beban: $totalJp Jam Pelajaran (JP) • $totalClasses Kelas ($classesList)',
                    style: GoogleFonts.plusJakartaSans(color: Colors.white.withValues(alpha: 0.9), fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            Text(
              'Menu Layanan Akademik',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 14),

            _buildHubTile(
              title: 'Jadwal Mengajar',
              desc: 'Rincian jadwal tatap muka harian, jam pelajaran, dan ruangan',
              icon: Icons.calendar_month_rounded,
              color: const Color(0xFF2B4C7E),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TeacherScheduleScreen())),
            ),
            const SizedBox(height: 12),
            _buildHubTile(
              title: 'Jurnal Mengajar',
              desc: 'Dokumentasi foto KBM, pencatatan materi, dan presensi kelas',
              icon: Icons.book_rounded,
              color: const Color(0xFF0D9488),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TeacherJournalScreen())),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHubTile({
    required String title,
    required String desc,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    desc,
                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
