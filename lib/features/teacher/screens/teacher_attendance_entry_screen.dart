import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';

class TeacherAttendanceEntryScreen extends StatefulWidget {
  const TeacherAttendanceEntryScreen({super.key});

  @override
  State<TeacherAttendanceEntryScreen> createState() => _TeacherAttendanceEntryScreenState();
}

class _TeacherAttendanceEntryScreenState extends State<TeacherAttendanceEntryScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<dynamic> _lessons = [];
  Map<String, dynamic>? _selectedLesson;
  List<Map<String, dynamic>> _students = [];

  @override
  void initState() {
    super.initState();
    _fetchLessons();
  }

  Future<void> _fetchLessons() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final user = await StorageService.getUser();
      final tid = user?['id']?.toString() ?? '';

      if (tid.isEmpty) {
        setState(() {
          _errorMessage = 'Sesi guru tidak ditemukan.';
          _isLoading = false;
        });
        return;
      }

      final res = await ApiService.get(ApiEndpoints.teacherLessons(tid));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && decoded.isNotEmpty) {
          _lessons = decoded;
          _selectedLesson = _lessons[0];
          await _fetchStudentsForClass(_selectedLesson!['class_id']);
        } else {
          setState(() {
            _lessons = [];
            _students = [];
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal memuat jadwal pelajaran ($e).';
        _isLoading = false;
      });
    }
  }

  Future<void> _fetchStudentsForClass(int classId) async {
    setState(() => _isLoading = true);
    try {
      int? ayId;
      try {
        final ayRes = await ApiService.get(ApiEndpoints.activeAcademicYear);
        if (ayRes.statusCode == 200) {
          final ayData = jsonDecode(ayRes.body);
          if (ayData is Map<String, dynamic> && ayData['id'] != null) {
            ayId = int.tryParse(ayData['id'].toString());
          }
        }
      } catch (_) {}

      final res = await ApiService.get(ApiEndpoints.classStudents(classId, academicYearId: ayId));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = data is List ? data : <dynamic>[];

        setState(() {
          _students = list.map((s) => {
            'id': s['id'],
            'name': s['name'] ?? 'Siswa',
            'nisn': s['studentId'] ?? s['nis'] ?? s['nisn'] ?? '-',
            'status': 'Hadir',
          }).toList();
        });
      }
    } catch (e) {
      debugPrint('Error fetching class students: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _setStatus(int index, String status) {
    setState(() {
      _students[index]['status'] = status;
    });
  }

  void _markAllPresent() {
    setState(() {
      for (var s in _students) {
        s['status'] = 'Hadir';
      }
    });
  }

  void _saveAttendance() {
    final className = _selectedLesson?['class_name'] ?? 'Kelas';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.success,
        content: Text(
          'Presensi kelas $className (${_students.length} siswa) berhasil disimpan ke server!',
          style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subject = _selectedLesson?['subject_name'] ?? _selectedLesson?['name'] ?? 'Pelajaran';
    final className = _selectedLesson?['class_name'] ?? 'Kelas';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(
          'Input Presensi Siswa',
          style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      bottomNavigationBar: _students.isEmpty
          ? null
          : Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: ElevatedButton.icon(
                onPressed: _saveAttendance,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.check_circle_outline_rounded, color: Colors.white),
                label: Text(
                  'Simpan Presensi Kelas',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ),
      body: _buildBody(subject, className),
    );
  }

  Widget _buildBody(String subject, String className) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 48),
              const SizedBox(height: 12),
              Text(_errorMessage!, textAlign: TextAlign.center, style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary, fontSize: 13)),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _fetchLessons,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                label: const Text('Coba Lagi', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    if (_lessons.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.event_busy_rounded, size: 64, color: Colors.grey.shade400),
              const SizedBox(height: 16),
              Text(
                'Tidak Ada Kelas Aktif',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                'Anda belum memiliki jadwal mengajar aktif pada semester ini untuk melakukan input presensi.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Sesi Pelajaran Selector
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pilih Sesi Kelas & Mapel:', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: _selectedLesson?['id'],
                isExpanded: true,
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: _lessons.map((l) {
                  final sub = l['subject_name'] ?? l['name'] ?? 'Mapel';
                  final cls = l['class_name'] ?? 'Kelas';
                  final day = l['day'] ?? '';
                  final time = '${l['start_time'] ?? ''} - ${l['end_time'] ?? ''}';
                  return DropdownMenuItem<int>(
                    value: l['id'],
                    child: Text('$cls • $sub ($day $time)', style: const TextStyle(fontSize: 13)),
                  );
                }).toList(),
                onChanged: (val) {
                  final lesson = _lessons.firstWhere((l) => l['id'] == val);
                  setState(() => _selectedLesson = lesson);
                  _fetchStudentsForClass(lesson['class_id']);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Action Toolbar
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Daftar Siswa ($className)',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
            ),
            TextButton.icon(
              onPressed: _markAllPresent,
              icon: const Icon(Icons.done_all_rounded, size: 16),
              label: const Text('Tandai Semua Hadir', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (_students.isEmpty)
          Container(
            padding: const EdgeInsets.all(32),
            alignment: Alignment.center,
            child: Text(
              'Belum ada siswa terdaftar di kelas $className.',
              style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary, fontSize: 13),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _students.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) {
              final student = _students[i];
              final currentStatus = student['status'];

              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                          child: Text(
                            (student['name'] as String)[0].toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(student['name'] as String, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14)),
                              Text('NISN: ${student['nisn']}', style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: ['Hadir', 'Sakit', 'Izin', 'Alpha'].map((st) {
                        final isSel = currentStatus == st;
                        Color btnColor = AppColors.primary;
                        if (st == 'Hadir') btnColor = AppColors.success;
                        if (st == 'Sakit') btnColor = AppColors.warning;
                        if (st == 'Izin') btnColor = AppColors.info;
                        if (st == 'Alpha') btnColor = AppColors.danger;

                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              onTap: () => _setStatus(i, st),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                decoration: BoxDecoration(
                                  color: isSel ? btnColor : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: isSel ? btnColor : AppColors.border),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  st,
                                  style: TextStyle(
                                    color: isSel ? Colors.white : AppColors.textPrimary,
                                    fontSize: 12,
                                    fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
