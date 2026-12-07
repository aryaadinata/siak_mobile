import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/cbt_security_service.dart';
import '../../../core/services/storage_service.dart';
import '../../auth/screens/login_screen.dart';
import '../services/cbt_api_service.dart';
import 'cbt_exam_screen.dart';

/// Portal Ujian CBT Mandiri Siswa (Terisolasi penuh ke apiCbt Port 5005 — 0% beban ke SIAK).
class CbtHomeScreen extends StatefulWidget {
  final bool isDirectCbtMode;

  const CbtHomeScreen({
    super.key,
    this.isDirectCbtMode = false,
  });

  @override
  State<CbtHomeScreen> createState() => _CbtHomeScreenState();
}

class _CbtHomeScreenState extends State<CbtHomeScreen> with WidgetsBindingObserver {
  static const Color _indigoPrimary = Color(0xFF4F46E5);
  static const Color _indigoDark = Color(0xFF312E81);

  Map<String, dynamic> _cbtUser = {};
  Uint8List? _decodedPhoto;
  String _resolvedPhotoUrl = '';
  List<Map<String, dynamic>> _exams = [];
  bool _isLoading = true;
  bool _isStartingExam = false;
  bool _isInExam = false;
  bool _isFetchingExams = false;
  bool _pendingRefresh = false;
  bool _sseConnected = false;
  int? _lastStateVersion;
  String? _errorMsg;
  String _filter = 'live'; // 'live' | 'completed'

  CbtSseConnection? _sseConn;
  Timer? _sseReconnectTimer;
  Timer? _fastVersionTimer;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initAndFetch();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopRealtimeSync();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && !_isInExam && !_isStartingExam) {
      _fetchAvailableExams(silent: true);
      if (!_sseConnected) {
        _connectRealtimeSse();
      }
    }
  }

  Uint8List? _decodeBase64Image(String dataUri) {
    try {
      final idx = dataUri.indexOf(',');
      if (idx == -1) return null;
      final b64 = dataUri.substring(idx + 1).replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(b64);
      return bytes.isNotEmpty ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _initAndFetch() async {
    final user = await StorageService.getCbtUser();
    final siakUser = await StorageService.getUser();
    final ecoData = await StorageService.getEcosystemCache();

    Uint8List? photoBytes;
    String resolvedPhotoUrl = '';

    final rawPhoto = (user?['photo']?.toString().trim().isNotEmpty == true)
        ? user!['photo'].toString().trim()
        : (siakUser?['photo']?.toString().trim() ?? '');

    if (rawPhoto.startsWith('data:image')) {
      photoBytes = _decodeBase64Image(rawPhoto);
    } else {
      final cachedB64 = ecoData?['student_photo_b64']?.toString().trim() ?? '';
      if (cachedB64.startsWith('data:image')) {
        photoBytes = _decodeBase64Image(cachedB64);
      }
      if (rawPhoto.isNotEmpty) {
        final resolved = ApiEndpoints.resolveMediaUrl(rawPhoto);
        if (resolved.isNotEmpty && !resolved.startsWith('data:image')) {
          resolvedPhotoUrl = resolved;
        }
      }
    }

    if (mounted) {
      setState(() {
        if (user != null) _cbtUser = user;
        _decodedPhoto = photoBytes;
        _resolvedPhotoUrl = resolvedPhotoUrl;
      });
    }
    await _fetchAvailableExams();
    if (mounted && !_isInExam) {
      _startRealtimeSync();
    }
  }

  void _startRealtimeSync() {
    _stopRealtimeSync();
    _connectRealtimeSse();

    // Fallback super ringan (RAM-only, 0 query DB) setiap 3 detik jika SSE belum terhubung
    _fastVersionTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted && !_isInExam && !_isStartingExam && !_sseConnected) {
        _checkStateVersionLight();
      }
    });

    // Safety sync penuh setiap 15 detik (jaminan konsistensi lintas worker)
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_isInExam && !_isStartingExam) {
        _fetchAvailableExams(silent: true);
      }
    });
  }

  void _stopRealtimeSync() {
    _sseReconnectTimer?.cancel();
    _sseReconnectTimer = null;
    _fastVersionTimer?.cancel();
    _fastVersionTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _sseConn?.close();
    _sseConn = null;
    _sseConnected = false;
  }

  Future<void> _connectRealtimeSse() async {
    if (!mounted || _isInExam) return;
    _sseReconnectTimer?.cancel();
    await _sseConn?.close();
    _sseConn = null;

    final conn = await CbtApiService.subscribeExamEvents(
      onConnectionChanged: (connected) {
        if (mounted && _sseConnected != connected) {
          setState(() => _sseConnected = connected);
        }
      },
      onEvent: (eventName, payload) {
        if (!mounted || _isInExam) return;
        final rawVer = payload['version'];
        final version = rawVer is int ? rawVer : int.tryParse('$rawVer');

        if (eventName == 'connected') {
          if (version != null && _lastStateVersion != null && version != _lastStateVersion) {
            _lastStateVersion = version;
            _fetchAvailableExams(silent: true);
          } else if (version != null) {
            _lastStateVersion = version;
          }
          return;
        }

        // Begitu proktor/guru klik Mulai Sesi / Hentikan Sesi / Buka Kunci -> langsung segarkan!
        if (version != null) {
          _lastStateVersion = version;
        }
        _fetchAvailableExams(silent: true);
      },
      onDisconnected: () {
        if (!mounted || _isInExam) return;
        _sseReconnectTimer?.cancel();
        _sseReconnectTimer = Timer(const Duration(seconds: 3), () {
          if (mounted && !_isInExam && !_sseConnected) {
            _connectRealtimeSse();
          }
        });
      },
    );

    if (mounted && !_isInExam) {
      _sseConn = conn;
    } else {
      await conn?.close();
    }
  }

  Future<void> _checkStateVersionLight() async {
    try {
      final res = await CbtApiService.get(
        ApiEndpoints.cbtExamStateVersion,
        timeout: const Duration(seconds: 4),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final rawVer = decoded['version'];
          final ver = rawVer is int ? rawVer : int.tryParse('$rawVer');
          if (ver != null) {
            if (_lastStateVersion != null && ver != _lastStateVersion) {
              _lastStateVersion = ver;
              await _fetchAvailableExams(silent: true);
            } else {
              _lastStateVersion = ver;
            }
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchAvailableExams({bool silent = false}) async {
    if (_isFetchingExams) {
      // Pastikan event perubahan terbaru yang masuk saat fetch sedang berjalan tidak terlewat
      _pendingRefresh = true;
      return;
    }
    _isFetchingExams = true;

    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _errorMsg = null;
      });
    }
    try {
      final res = await CbtApiService.get(ApiEndpoints.cbtAvailableExams);
      if (res.statusCode == 401) {
        if (mounted) {
          setState(() => _errorMsg = 'Sesi CBT telah berakhir. Silakan login kembali.');
        }
        return;
      }
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true) {
        final rawList = decoded['exams'];
        final list = (rawList is List) ? rawList.whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];
        if (mounted) {
          setState(() {
            _exams = list;
            _errorMsg = null;
          });
        }
      } else if (!silent && mounted) {
        setState(() {
          _errorMsg = (decoded is Map<String, dynamic> ? (decoded['detail'] ?? decoded['error'])?.toString() : null) ??
              'Gagal memuat daftar ujian dari server CBT.';
        });
      }
    } catch (e) {
      if (!silent && mounted) {
        setState(() {
          _errorMsg = 'Tidak dapat terhubung ke server CBT (${ApiEndpoints.cbtBaseUrl}). Pastikan layanan CBT port 5005 aktif.\nDetail: $e';
        });
      }
    } finally {
      _isFetchingExams = false;
      if (!silent && mounted) {
        setState(() => _isLoading = false);
      }
      if (_pendingRefresh && mounted && !_isInExam) {
        _pendingRefresh = false;
        Future.microtask(() => _fetchAvailableExams(silent: true));
      }
    }
  }

  Future<void> _handleExamAction(Map<String, dynamic> exam) async {
    final isSessionActive = exam['is_session_active'] == true;
    final sessionStatus = (exam['session_status']?.toString() ?? 'not_started').toLowerCase();
    final requiresToken = exam['requires_token'] == true;

    if (sessionStatus == 'submitted') return;

    if (!isSessionActive) {
      _showInfoDialog(
        title: 'Sesi Belum Dibuka',
        message: 'Sesi ujian ini belum dibuka atau sedang dihentikan oleh guru / pengawas ruangan. Mohon tunggu instruksi pengawas.',
        isWarning: true,
      );
      return;
    }

    // Jika sesi sudah berlangsung / terkunci, langsung lanjutkan tanpa minta token ulang
    if (sessionStatus == 'in_progress' || sessionStatus == 'locked') {
      await _executeStartExam(exam, tokenCode: '');
      return;
    }

    if (requiresToken) {
      await _showTokenInputDialog(exam);
      return;
    }

    await _executeStartExam(exam, tokenCode: '');
  }

  Future<void> _showTokenInputDialog(Map<String, dynamic> exam) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _CbtTokenInputDialog(
        subjectTitle: exam['subject_name']?.toString() ?? exam['title']?.toString() ?? 'Ujian CBT',
        onSubmitToken: (code) => _executeStartExam(exam, tokenCode: code, popDialogContext: ctx),
      ),
    );
  }

  /// Mengembalikan pesan error jika gagal, atau null jika berhasil membuka layar ujian.
  Future<String?> _executeStartExam(
    Map<String, dynamic> exam, {
    required String tokenCode,
    BuildContext? popDialogContext,
  }) async {
    if (_isStartingExam) return null;
    setState(() => _isStartingExam = true);
    try {
      final deviceId = await StorageService.getOrCreateCbtDeviceId();
      final detailedDevice = await CbtSecurityService.getDetailedDeviceInfo();
      final examId = int.tryParse('${exam['id']}') ?? 0;
      final subjectId = exam['subject_id'] != null ? int.tryParse('${exam['subject_id']}') : null;

      final res = await CbtApiService.post(ApiEndpoints.cbtStartExam, {
        'exam_id': examId,
        'subject_id': ?subjectId,
        'token': tokenCode,
        'device_id': deviceId,
        'device_info': detailedDevice,
        'browser_info': 'Cendekia CBT Mobile App',
      });

      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true) {
        if (popDialogContext != null && popDialogContext.mounted) {
          Navigator.pop(popDialogContext);
        }
        if (!mounted) return null;
        _isInExam = true;
        _stopRealtimeSync();
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CbtExamScreen(
              examId: examId,
              subjectId: subjectId,
              initialStartData: decoded,
              cbtUser: _cbtUser,
            ),
          ),
        );
        // Segarkan daftar ujian & aktifkan kembali live sync saat kembali dari layar pengerjaan
        _isInExam = false;
        if (mounted) {
          await _fetchAvailableExams();
          _startRealtimeSync();
        }
        return null;
      } else {
        final errMsg = (decoded is Map<String, dynamic> ? (decoded['detail'] ?? decoded['error'])?.toString() : null) ??
            'Tidak dapat memulai sesi ujian.';
        if (popDialogContext == null && mounted) {
          _showInfoDialog(title: 'Tidak Dapat Masuk Ujian', message: errMsg, isWarning: true);
        }
        return errMsg;
      }
    } catch (e) {
      final errMsg = 'Koneksi ke server CBT gagal ($e).';
      if (popDialogContext == null && mounted) {
        _showInfoDialog(title: 'Koneksi Terputus', message: errMsg, isWarning: true);
      }
      return errMsg;
    } finally {
      if (mounted) setState(() => _isStartingExam = false);
    }
  }

  void _showInfoDialog({required String title, required String message, bool isWarning = false}) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(
              isWarning ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
              color: isWarning ? AppColors.warning : _indigoPrimary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title, style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 15)),
            ),
          ],
        ),
        content: Text(message, style: GoogleFonts.plusJakartaSans(fontSize: 12.8, height: 1.45)),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _indigoPrimary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleExitOrLogout() async {
    if (!widget.isDirectCbtMode) {
      Navigator.pop(context);
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Keluar Mode Ujian CBT?', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text(
          'Anda akan keluar dari sesi ujian CBT dan kembali ke halaman login.',
          style: GoogleFonts.plusJakartaSans(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await StorageService.clearCbtAuth();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  Widget _buildFilterChip(String id, String label, int count) {
    final selected = _filter == id;
    return ChoiceChip(
      label: Text(
        '$label ($count)',
        style: GoogleFonts.plusJakartaSans(
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          color: selected ? Colors.white : AppColors.textPrimary,
        ),
      ),
      selected: selected,
      selectedColor: _indigoPrimary,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? _indigoPrimary : AppColors.border),
      onSelected: (_) => setState(() => _filter = id),
    );
  }

  Widget _buildExamCard(Map<String, dynamic> exam) {
    final title = exam['title']?.toString() ?? 'Ujian CBT';
    final subject = exam['subject_name']?.toString() ?? 'Mata Pelajaran';
    final examType = (exam['exam_type']?.toString() ?? 'daily').toUpperCase();
    final duration = exam['duration_minutes'] ?? 60;
    final totalQ = exam['total_questions'] ?? 0;
    final sessionStatus = (exam['session_status']?.toString() ?? 'not_started').toLowerCase();
    final isSessionRunning = exam['is_session_active'] == true;
    final isSubmitted = sessionStatus == 'submitted';
    final isDone = isSubmitted;
    final isLocked = isSessionRunning && sessionStatus == 'locked';
    final isInProgress = isSessionRunning && sessionStatus == 'in_progress';
    final isLive = isSessionRunning && !isSubmitted;
    final requiresToken = exam['requires_token'] == true && sessionStatus == 'not_started';
    final sched = exam['schedule_info'] as Map<String, dynamic>?;
    final schedDate = sched?['exam_date']?.toString() ?? '';
    final schedStart = sched?['start_time']?.toString() ?? '';
    final schedEnd = sched?['end_time']?.toString() ?? '';
    final score = isSubmitted ? exam['score'] : null;

    Color badgeBg;
    Color badgeFg;
    if (isDone) {
      badgeBg = const Color(0xFFEEF2FF);
      badgeFg = _indigoPrimary;
    } else if (isLocked) {
      badgeBg = const Color(0xFFFFF1F2);
      badgeFg = AppColors.danger;
    } else if (isLive) {
      badgeBg = const Color(0xFFECFDF5);
      badgeFg = const Color(0xFF047857);
    } else {
      badgeBg = const Color(0xFFFFFBEB);
      badgeFg = const Color(0xFFB45309);
    }

    final showScore = (exam['show_score'] == true || exam['show_results'] == 1 || exam['show_results'] == true) && score != null;
    final IconData statusIcon = isDone
        ? Icons.assignment_turned_in_rounded
        : isLocked
            ? Icons.lock_rounded
            : isLive
                ? Icons.quiz_rounded
                : Icons.event_note_rounded;
    final Color statusAccent = isDone
        ? _indigoPrimary
        : isLocked
            ? AppColors.danger
            : isLive
                ? const Color(0xFF059669)
                : AppColors.accent;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isLocked
              ? const Color(0xFFFECDD3)
              : isLive
                  ? const Color(0xFFA7F3D0)
                  : Colors.transparent,
          width: (isLocked || isLive) ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: (isLive || isLocked)
              ? (_isStartingExam ? null : () => _handleExamAction(exam))
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Tag Jenis Ujian & Token
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  runSpacing: 3,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        examType == 'SAS' ? 'SAS / UJIAN SEKOLAH' : 'ULANGAN HARIAN',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: _indigoPrimary,
                        ),
                      ),
                    ),
                    if (requiresToken)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.vpn_key_rounded, size: 9.5, color: Color(0xFFB45309)),
                            SizedBox(width: 2),
                            Text('Token', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                // Ikon Two-Tone bergaya kartu menu SIAK + lencana status
                SizedBox(
                  width: 50,
                  height: 44,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 44,
                        height: 42,
                        decoration: BoxDecoration(
                          color: _indigoPrimary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(statusIcon, size: 24, color: _indigoDark),
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 19,
                          height: 19,
                          decoration: BoxDecoration(
                            color: statusAccent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: Icon(
                            isDone
                                ? Icons.check_rounded
                                : isLocked
                                    ? Icons.lock_outline_rounded
                                    : isLive
                                        ? Icons.play_arrow_rounded
                                        : Icons.schedule_rounded,
                            size: 10.5,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                // Nama Mata Pelajaran & Judul Paket
                Text(
                  subject,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                    height: 1.18,
                  ),
                ),
                if (title.isNotEmpty && title != subject) ...[
                  const SizedBox(height: 2),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.8,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 5),
                // Informasi Lengkap: Durasi, Jumlah Soal & Jadwal
                Text(
                  '$duration menit • $totalQ soal',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (schedDate.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    schedStart.isNotEmpty
                        ? '$schedDate • $schedStart${schedEnd.isNotEmpty ? '-$schedEnd' : ''}'
                        : schedDate,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                const Spacer(),
                // Pill Status / Aksi Kompak
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: isDone
                        ? (showScore ? const Color(0xFFECFDF5) : badgeBg)
                        : isLocked
                            ? AppColors.danger
                            : isLive
                                ? _indigoPrimary
                                : badgeBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isDone
                        ? (showScore ? 'Nilai: $score' : 'Dikumpulkan')
                        : isLocked
                            ? 'Buka Kunci'
                            : isLive
                                ? (isInProgress ? 'Lanjutkan' : 'Kerjakan')
                                : 'Menunggu Sesi',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w800,
                      color: isDone
                          ? (showScore ? const Color(0xFF047857) : badgeFg)
                          : (isLive || isLocked)
                              ? Colors.white
                              : badgeFg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isExamSubmitted(Map<String, dynamic> e) =>
        (e['session_status']?.toString().toLowerCase() ?? '') == 'submitted';
    bool isExamDone(Map<String, dynamic> e) => isExamSubmitted(e);
    bool isExamLive(Map<String, dynamic> e) => e['is_session_active'] == true && !isExamSubmitted(e);

    final liveCount = _exams.where(isExamLive).length;
    final doneCount = _exams.where(isExamDone).length;

    final filteredExams = (_filter == 'all'
            ? List<Map<String, dynamic>>.from(_exams)
            : _exams.where((e) {
                if (_filter == 'live') return isExamLive(e);
                if (_filter == 'completed') return isExamDone(e);
                return true;
              }).toList())
      ..sort((a, b) {
        int priority(Map<String, dynamic> e) {
          final active = e['is_session_active'] == true;
          final st = e['session_status']?.toString().toLowerCase() ?? '';
          if (active && st == 'in_progress') return 1;
          if (active && st != 'submitted') return 2;
          if (!active && st != 'submitted') return 3;
          return 4;
        }
        return priority(a).compareTo(priority(b));
      });

    final studentName = _cbtUser['name']?.toString() ?? 'Peserta Ujian';
    final className = _cbtUser['class_name']?.toString() ?? '-';
    final nisn = _cbtUser['nisn']?.toString() ?? _cbtUser['nis']?.toString() ?? '-';
    final initial = studentName.trim().isNotEmpty ? studentName.trim()[0].toUpperCase() : 'P';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: _indigoDark,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // ==================== HEADER INDIGO (SELARAS MODUL LAIN) ====================
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 12, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (!widget.isDirectCbtMode && Navigator.canPop(context)) ...[
                          InkWell(
                            onTap: () => Navigator.maybePop(context),
                            borderRadius: BorderRadius.circular(10),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 19),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            'CBT UJIAN',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.9,
                              color: AppColors.goldBrand,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: (_sseConnected ? const Color(0xFF6EE7B7) : const Color(0xFFFCD34D))
                                  .withValues(alpha: 0.65),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6.5,
                                height: 6.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _sseConnected ? const Color(0xFF34D399) : const Color(0xFFFBBF24),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _sseConnected ? 'Live' : 'Sync',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Perbarui Daftar Ujian',
                          onPressed: _fetchAvailableExams,
                          icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 22),
                        ),
                        IconButton(
                          tooltip: widget.isDirectCbtMode ? 'Keluar CBT' : 'Kembali ke SIAK',
                          onPressed: _handleExitOrLogout,
                          icon: Icon(
                            widget.isDirectCbtMode ? Icons.logout_rounded : Icons.close_rounded,
                            color: Colors.white,
                            size: 21,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Profil Peserta di Header
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.2),
                          ),
                          child: SizedBox(
                            width: 60,
                            height: 60,
                            child: ClipOval(
                              child: Container(
                                color: Colors.white.withValues(alpha: 0.18),
                                alignment: Alignment.center,
                                child: _decodedPhoto != null
                                    ? Image.memory(
                                        _decodedPhoto!,
                                        width: 60,
                                        height: 60,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Text(
                                          initial,
                                          style: GoogleFonts.plusJakartaSans(
                                            color: Colors.white,
                                            fontSize: 21,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      )
                                    : (_resolvedPhotoUrl.isNotEmpty
                                        ? Image.network(
                                            _resolvedPhotoUrl,
                                            width: 60,
                                            height: 60,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => Text(
                                              initial,
                                              style: GoogleFonts.plusJakartaSans(
                                                color: Colors.white,
                                                fontSize: 21,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          )
                                        : Text(
                                            initial,
                                            style: GoogleFonts.plusJakartaSans(
                                              color: Colors.white,
                                              fontSize: 21,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          )),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                studentName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Siswa - $className',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'NIS/NISN : $nisn',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white.withValues(alpha: 0.78),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ==================== SHEET KONTEN MEMBULAT ====================
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: RefreshIndicator(
                    onRefresh: _fetchAvailableExams,
                    color: _indigoPrimary,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                      children: [
                        // Strip Proteksi Anti-Kecurangan Ringkas (tanpa duplikasi identitas)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFC7D2FE)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.security_rounded, size: 15, color: _indigoPrimary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Proteksi Anti-Kecurangan Aktif: Anti-Screenshot, Anti-Split Screen & Deteksi Pindah Aplikasi.',
                                  style: GoogleFonts.plusJakartaSans(
                                    color: _indigoDark,
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Filter Chips (Berlangsung | Selesai — Default: Berlangsung)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _buildFilterChip('live', 'Berlangsung', liveCount),
                              const SizedBox(width: 8),
                              _buildFilterChip('completed', 'Selesai', doneCount),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        if (_isLoading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 48),
                            child: Center(child: CircularProgressIndicator(color: _indigoPrimary)),
                          )
                        else if (_errorMsg != null)
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFFECACA)),
                            ),
                            child: Column(
                              children: [
                                const Icon(Icons.cloud_off_rounded, color: AppColors.danger, size: 36),
                                const SizedBox(height: 8),
                                Text(
                                  _errorMsg!,
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12.5, color: const Color(0xFF991B1B)),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(backgroundColor: _indigoPrimary, foregroundColor: Colors.white),
                                  onPressed: _fetchAvailableExams,
                                  icon: const Icon(Icons.refresh_rounded, size: 17),
                                  label: const Text('Coba Hubungkan Ulang'),
                                ),
                              ],
                            ),
                          )
                        else if (filteredExams.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(28),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              children: [
                                const Icon(Icons.assignment_turned_in_outlined, size: 42, color: AppColors.textMuted),
                                const SizedBox(height: 10),
                                Text(
                                  'Belum Ada Ujian Tersedia',
                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Daftar ujian untuk kelas $className akan muncul otomatis begitu guru atau pengawas memulai sesi ujian.',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                                ),
                              ],
                            ),
                          )
                        else
                          // Grid Responsif Bergaya Kartu Menu SIAK (HP: 2 kolom, Tablet: 3 kolom, Tablet Lebar: 4 kolom)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final w = constraints.maxWidth;
                              final cols = w >= 880 ? 4 : (w >= 540 ? 3 : 2);
                              return GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: filteredExams.length,
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                  mainAxisExtent: 222,
                                ),
                                itemBuilder: (_, idx) => _buildExamCard(filteredExams[idx]),
                              );
                            },
                          ),

                        const SizedBox(height: 18),

                        // Kartu Panduan Singkat Penggunaan CBT (Selaras Web CBT)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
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
                                  const Icon(Icons.menu_book_rounded, size: 16, color: _indigoPrimary),
                                  const SizedBox(width: 7),
                                  Text(
                                    'PANDUAN SINGKAT CBT',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ...[
                                'Tunggu hingga pengawas/guru memulai sesi — kartu ujian akan muncul otomatis di tab Berlangsung.',
                                'Ketuk Mulai Ujian lalu masukkan Kode Token yang dibagikan oleh pengawas ruangan.',
                                'Pilih jawaban dengan teliti. Gunakan daftar nomor soal untuk berpindah soal atau menandai Ragu-Ragu.',
                                'Setelah seluruh soal terjawab, tekan tombol Kumpulkan / Selesai sebelum waktu habis.',
                              ].asMap().entries.map(
                                (entry) => Padding(
                                  padding: const EdgeInsets.only(bottom: 7),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 18,
                                        height: 18,
                                        margin: const EdgeInsets.only(top: 1, right: 8),
                                        alignment: Alignment.center,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFFEEF2FF),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Text(
                                          '${entry.key + 1}',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: _indigoPrimary,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          entry.value,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11.5,
                                            color: AppColors.textSecondary,
                                            height: 1.4,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Kartu Tata Tertib & Sistem Anti-Curang (Selaras Web CBT)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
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
                                  const Icon(Icons.verified_user_rounded, size: 16, color: Color(0xFF059669)),
                                  const SizedBox(width: 7),
                                  Text(
                                    'TATA TERTIB & SISTEM ANTI-CURANG',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 9),
                              ...[
                                'Ujian otomatis berjalan dalam mode Layar Penuh (Fullscreen) dengan proteksi anti-screenshot.',
                                'Dilarang berpindah aplikasi, membuka split-screen, atau menutup jendela ujian.',
                                'Setiap pelanggaran tercatat oleh pengawas ruang. Jika melebihi batas, layar akan terkunci otomatis.',
                                'Jawaban tersimpan otomatis ke server CBT setiap kali Anda memilih opsi.',
                              ].map(
                                (rule) => Padding(
                                  padding: const EdgeInsets.only(bottom: 5),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('• ', style: GoogleFonts.plusJakartaSans(fontSize: 12, fontWeight: FontWeight.bold, color: _indigoPrimary)),
                                      Expanded(
                                        child: Text(
                                          rule,
                                          style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog input token ujian dengan lifecycle TextEditingController yang aman
/// (di-dispose di State.dispose() setelah animasi tutup dialog benar-benar selesai).
class _CbtTokenInputDialog extends StatefulWidget {
  final String subjectTitle;
  final Future<String?> Function(String code) onSubmitToken;

  const _CbtTokenInputDialog({
    required this.subjectTitle,
    required this.onSubmitToken,
  });

  @override
  State<_CbtTokenInputDialog> createState() => _CbtTokenInputDialogState();
}

class _CbtTokenInputDialogState extends State<_CbtTokenInputDialog> {
  static const Color _indigoPrimary = Color(0xFF4F46E5);
  static const Color _indigoDark = Color(0xFF312E81);

  final TextEditingController _tokenCtrl = TextEditingController();
  String? _dialogError;
  bool _submittingToken = false;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final code = _tokenCtrl.text.trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _dialogError = 'Token ujian tidak boleh kosong.');
      return;
    }
    setState(() {
      _submittingToken = true;
      _dialogError = null;
    });
    final err = await widget.onSubmitToken(code);
    if (err != null && mounted) {
      setState(() {
        _submittingToken = false;
        _dialogError = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_submittingToken,
      child: Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: [_indigoDark, _indigoPrimary]),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.vpn_key_rounded, color: Color(0xFFD3DCEB), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Masukkan Token Ujian',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                            ),
                          ),
                          Text(
                            widget.subjectTitle,
                            style: GoogleFonts.plusJakartaSans(
                              color: const Color(0xFFE0E7FF),
                              fontSize: 11,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _submittingToken ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Minta kode token aktif dari Pengawas Ruangan lalu ketik di bawah ini:',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _tokenCtrl,
                      textCapitalization: TextCapitalization.characters,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 4,
                        color: _indigoDark,
                      ),
                      decoration: InputDecoration(
                        hintText: 'TOKEN',
                        filled: true,
                        fillColor: const Color(0xFFF3F5F9),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: _indigoPrimary, width: 2),
                        ),
                      ),
                      onChanged: (_) {
                        if (_dialogError != null) setState(() => _dialogError = null);
                      },
                      onSubmitted: (_) {
                        if (!_submittingToken) _handleSubmit();
                      },
                    ),
                    if (_dialogError != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(
                          _dialogError!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _submittingToken ? null : () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            child: const Text('Batal'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _indigoPrimary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                              elevation: 0,
                            ),
                            onPressed: _submittingToken ? null : _handleSubmit,
                            icon: _submittingToken
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : const Icon(Icons.play_arrow_rounded, size: 19),
                            label: Text(
                              _submittingToken ? 'Memverifikasi...' : 'Mulai Ujian',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
