import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import 'counseling/teacher_counselor_classes_screen.dart';
import 'counseling/teacher_counselor_attendance_screen.dart';
import 'counseling/teacher_counseling_discipline_screen.dart';
import 'counseling/teacher_counseling_journal_screen.dart';
import 'counseling/teacher_counseling_letters_screen.dart';
import 'counseling/teacher_counseling_career_screen.dart';

/// Pusat Layanan Bimbingan Konseling (Guru BK) — menghubungkan seluruh modul
/// layanan BK secara riil sesuai versi Web NextSiak.
class TeacherCounselingScreen extends StatelessWidget {
  const TeacherCounselingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Layanan Bimbingan Konseling (BK)',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 16.5,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1A2B4C), Color(0xFF1B3B6F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.psychology_rounded, color: Colors.white, size: 38),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Portal Terpadu Guru BK',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Kelola kelas binaan, kehadiran, kedisiplinan, jurnal konseling, surat resmi, dan bimbingan karir siswa.',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildTile(
            context,
            title: 'Kelas Binaan',
            subtitle: 'Daftar siswa & profil rombongan belajar binaan BK',
            icon: Icons.groups_rounded,
            color: const Color(0xFF0D9488),
            screen: const TeacherCounselorClassesScreen(),
          ),
          _buildTile(
            context,
            title: 'Rekap Kehadiran',
            subtitle: 'Monitoring presensi, deteksi alpa & riwayat kehadiran siswa',
            icon: Icons.fact_check_rounded,
            color: const Color(0xFF0284C7),
            screen: const TeacherCounselorAttendanceScreen(),
          ),
          _buildTile(
            context,
            title: 'Kedisiplinan (Pelanggaran & Laporan Guru)',
            subtitle: 'Input pelanggaran tata tertib & tindak lanjut laporan Wali Kelas',
            icon: Icons.gavel_rounded,
            color: const Color(0xFFE11D48),
            screen: const TeacherCounselingDisciplineScreen(),
          ),
          _buildTile(
            context,
            title: 'Jurnal Konseling & Kunjungan Rumah',
            subtitle: 'Catatan layanan konseling, Home Visit & cetak laporan PDF',
            icon: Icons.forum_rounded,
            color: const Color(0xFF1B3B6F),
            screen: const TeacherCounselingJournalScreen(),
          ),
          _buildTile(
            context,
            title: 'Kelola Surat Resmi BK',
            subtitle: 'Surat Peringatan (SP 1–3), Pemanggilan Ortu & Home Visit PDF',
            icon: Icons.mail_outline_rounded,
            color: const Color(0xFFD97706),
            screen: const TeacherCounselingLettersScreen(),
          ),
          _buildTile(
            context,
            title: 'Bimbingan Karir / Minat Bakat',
            subtitle: 'Pemetaan minat kuliah, bekerja, kedinasan & hasil asesmen',
            icon: Icons.explore_rounded,
            color: const Color(0xFF1B3B6F),
            screen: const TeacherCounselingCareerScreen(),
          ),
        ],
      ),
    );
  }

  Widget _buildTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Widget screen,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
