import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';

class StudentAttendanceScreen extends StatelessWidget {
  const StudentAttendanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text('Riwayat Presensi Siswa', style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              children: [
                _buildStatBox('Hadir', '96%', AppColors.success),
                const SizedBox(width: 10),
                _buildStatBox('Sakit', '2 Hari', AppColors.info),
                const SizedBox(width: 10),
                _buildStatBox('Izin', '1 Hari', AppColors.warning),
                const SizedBox(width: 10),
                _buildStatBox('Alpha', '0', AppColors.danger),
              ],
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Presensi Bulan Ini (November 2026)', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 12),
                  _buildAttendanceRow('Kamis, 26 Nov 2026', '06:45 WIB', 'Hadir Tepat Waktu', AppColors.success),
                  const Divider(),
                  _buildAttendanceRow('Rabu, 25 Nov 2026', '06:50 WIB', 'Hadir Tepat Waktu', AppColors.success),
                  const Divider(),
                  _buildAttendanceRow('Selasa, 24 Nov 2026', '06:40 WIB', 'Hadir Tepat Waktu', AppColors.success),
                  const Divider(),
                  _buildAttendanceRow('Senin, 23 Nov 2026', 'Surat Dokter', 'Sakit (Disetujui)', AppColors.info),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        child: Column(
          children: [
            Text(value, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16, color: color)),
            const SizedBox(height: 4),
            Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _buildAttendanceRow(String date, String time, String status, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(date, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600, fontSize: 13)),
              Text(time, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
            child: Text(status, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 11, color: color)),
          ),
        ],
      ),
    );
  }
}
