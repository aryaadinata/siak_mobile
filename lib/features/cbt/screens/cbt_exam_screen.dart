import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/cbt_security_service.dart';
import '../../../core/services/storage_service.dart';
import '../services/cbt_api_service.dart';
import '../widgets/cbt_html_content.dart';

/// Layar Pengerjaan Ujian CBT Mobile dengan Proteksi Anti-Kecurangan Native Penuh:
/// - FLAG_SECURE (Anti-Screenshot & Anti-Rekam Layar)
/// - Immersive Sticky Fullscreen + Android Screen Pinning (Lock Task)
/// - Deteksi Pindah Aplikasi, Kehilangan Fokus (Notifikasi/Floating App), dan Split-Screen
/// - Blackout Overlay instan + Time-Away Lockout + Kode Buka Kunci 6 Digit Pengawas
/// - Heartbeat real-time (10 detik normal / 3 detik terkunci) & Auto-Save jawaban
class CbtExamScreen extends StatefulWidget {
  final int examId;
  final int? subjectId;
  final Map<String, dynamic> initialStartData;
  final Map<String, dynamic> cbtUser;

  const CbtExamScreen({
    super.key,
    required this.examId,
    this.subjectId,
    required this.initialStartData,
    required this.cbtUser,
  });

  @override
  State<CbtExamScreen> createState() => _CbtExamScreenState();
}

class _CbtExamScreenState extends State<CbtExamScreen> with WidgetsBindingObserver {
  static const Color _indigoPrimary = Color(0xFF4F46E5);
  static const Color _indigoDark = Color(0xFF312E81);

  late int _sessionId;
  late String _examTitle;
  late String _subjectName;
  late List<Map<String, dynamic>> _questions;
  final Map<int, Map<String, dynamic>> _answers = {}; // qId -> {'answer': String, 'is_doubtful': bool}

  // Konfigurasi Anti-Cheat dari server CBT
  bool _acEnabled = true;
  bool _acFullscreen = true;
  bool _acTabSwitch = true;
  bool _acWindowBlur = true;
  bool _acAutoLock = true;
  int _acMaxViolations = 3;
  int _acTimeAwaySeconds = 5;

  int _currentIdx = 0;
  int _remainingSeconds = 3600;
  int _lastPingMs = 25;
  bool _isLocked = false;
  String? _lockReason;
  int _lockCount = 0;
  bool _isOffscreen = false;
  bool _isScreenCaptured = false;
  bool _isSubmitting = false;
  bool _isCompleted = false;
  bool _isScreenPinned = false;
  String? _warningNotice;

  final _unlockCodeCtrl = TextEditingController();
  String? _unlockError;
  bool _unlockingWithCode = false;

  Timer? _countdownTimer;
  Timer? _heartbeatTimer;
  Timer? _timeAwayTimer;
  DateTime? _awayStartedAt;
  Timer? _warningClearTimer;
  DateTime? _lastViolationSentAt;
  DateTime? _examEnteredAt;
  bool _isDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _examEnteredAt = DateTime.now();
    _hydrateFromStartData(widget.initialStartData);
    _initSecurityAndTimers();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _heartbeatTimer?.cancel();
    _timeAwayTimer?.cancel();
    _warningClearTimer?.cancel();
    _unlockCodeCtrl.dispose();
    CbtSecurityService.clearListeners();
    CbtSecurityService.disableExamMode();
    super.dispose();
  }

  void _hydrateFromStartData(Map<String, dynamic> data) {
    _sessionId = int.tryParse('${data['session_id']}') ?? 0;
    _examTitle = data['exam_title']?.toString() ?? 'Ujian CBT';
    _subjectName = data['subject_name']?.toString() ?? 'Mata Pelajaran';
    _remainingSeconds = int.tryParse('${data['remaining_seconds']}') ?? 3600;
    _isLocked = (data['status']?.toString().toLowerCase() == 'locked');

    final rawQuestions = data['questions'];
    _questions = (rawQuestions is List)
        ? rawQuestions.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];

    final rawSaved = data['saved_answers'];
    if (rawSaved is Map) {
      for (final entry in rawSaved.entries) {
        final qId = int.tryParse('${entry.key}');
        final val = entry.value;
        if (qId != null && val is Map) {
          _answers[qId] = {
            'answer': (val['answer']?.toString() ?? ''),
            'is_doubtful': val['is_doubtful'] == true,
          };
        }
      }
    }

    final ac = data['anticheat'];
    if (ac is Map) {
      _acEnabled = ac['anticheat_enabled'] != false;
      _acFullscreen = ac['anticheat_fullscreen'] != false;
      _acTabSwitch = ac['anticheat_tab_switch'] != false;
      _acWindowBlur = ac['anticheat_window_blur'] != false;
      _acAutoLock = ac['anticheat_auto_lock'] != false;
      _acMaxViolations = int.tryParse('${ac['anticheat_max_violations']}') ?? 3;
      _acTimeAwaySeconds = int.tryParse('${ac['anticheat_time_away_seconds']}') ?? 5;
    }

    _restoreLastQuestionIndex(data['last_answered_question_id']);
  }

  Future<void> _restoreLastQuestionIndex(dynamic serverLastQid) async {
    if (_questions.isEmpty) return;
    final saved = await StorageService.getCbtLastQuestion(widget.examId, widget.subjectId ?? 0);
    int resumeIdx = -1;
    if (saved['qid'] != null) {
      resumeIdx = _questions.indexWhere((q) => int.tryParse('${q['id']}') == saved['qid']);
    }
    if (resumeIdx < 0 && saved['idx'] != null && saved['idx']! >= 0 && saved['idx']! < _questions.length) {
      resumeIdx = saved['idx']!;
    }
    if (resumeIdx < 0 && serverLastQid != null) {
      final sid = int.tryParse('$serverLastQid');
      if (sid != null) {
        resumeIdx = _questions.indexWhere((q) => int.tryParse('${q['id']}') == sid);
      }
    }
    if (resumeIdx < 0 && _answers.isNotEmpty) {
      resumeIdx = _questions.indexWhere((q) {
        final qid = int.tryParse('${q['id']}');
        return qid != null && (_answers[qid]?['answer']?.toString().isEmpty ?? true);
      });
    }
    if (resumeIdx > 0 && resumeIdx < _questions.length && mounted) {
      setState(() => _currentIdx = resumeIdx);
    }
  }

  Future<void> _initSecurityAndTimers() async {
    if (_acEnabled) {
      await CbtSecurityService.enableExamMode(
        fullscreen: _acFullscreen,
        pinScreen: false, // Dapat dikunci juga via tombol Pin di header agar tidak memicu dialog OS tak terduga saat init
      );
      final multi = await CbtSecurityService.isInMultiWindowMode();
      if (multi && mounted) {
        _handleAwayStart('split_screen');
      }
      final captured = await CbtSecurityService.isScreenCaptured();
      if (captured && mounted) {
        setState(() => _isScreenCaptured = true);
        _reportViolation('screen_capture');
      }
      final pinned = await CbtSecurityService.isLockTaskActive();
      if (mounted) setState(() => _isScreenPinned = pinned);
    }

    CbtSecurityService.registerListeners(
      onFocusLost: () {
        // Beri masa tenggang 1.5 detik pertama saat layar baru masuk fullscreen
        if (_isWithinStartupGrace()) return;
        if (!_acEnabled || !_acWindowBlur || _isLocked || _isCompleted || _isSubmitting || _isDialogOpen) return;
        _handleAwayStart('window_blur');
      },
      onFocusGained: () {
        _handleAwayEnd();
      },
      onMultiWindowChanged: (isMulti) {
        if (isMulti && _acEnabled && !_isLocked && !_isCompleted) {
          _handleAwayStart('split_screen');
        }
      },
      onScreenshotDetected: () {
        if (!_acEnabled || _isCompleted || _isSubmitting) return;
        if (mounted) {
          setState(() {
            _warningNotice = 'Tangkapan layar (Screenshot) terdeteksi dan langsung dilaporkan ke pengawas!';
          });
        }
        _reportViolation('screen_capture');
      },
      onScreenCapturedChanged: (isCaptured) {
        if (!_acEnabled || _isCompleted) return;
        if (mounted && _isScreenCaptured != isCaptured) {
          setState(() => _isScreenCaptured = isCaptured);
        }
        if (isCaptured && !_isLocked && !_isSubmitting) {
          _reportViolation('screen_capture');
        }
      },
    );

    _startCountdownTimer();
    _startHeartbeatTimer();
  }

  bool _isWithinStartupGrace() {
    if (_examEnteredAt == null) return false;
    return DateTime.now().difference(_examEnteredAt!).inMilliseconds < 1800;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isCompleted || _isSubmitting || !_acEnabled) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_acTabSwitch && !_isLocked) {
        _handleAwayStart('app_switch');
      }
    } else if (state == AppLifecycleState.inactive) {
      if (_isWithinStartupGrace() || _isDialogOpen) return;
      if (_acWindowBlur && !_isLocked) {
        _handleAwayStart('window_blur');
      }
    } else if (state == AppLifecycleState.resumed) {
      _handleAwayEnd();
      if (_acFullscreen) {
        CbtSecurityService.enableExamMode(fullscreen: true, pinScreen: false);
      }
    }
  }

  void _handleAwayStart(String violationType) {
    if (_isLocked || _isCompleted || _isSubmitting || !_acEnabled) return;
    // Cegah pencatatan ganda (misal inactive + paused pada 1x perpindahan aplikasi)
    if (_isOffscreen) return;
    _awayStartedAt = DateTime.now();
    if (mounted) {
      setState(() => _isOffscreen = true);
    }
    _reportViolation(violationType);

    if (_acAutoLock && _acMaxViolations > 1) {
      _timeAwayTimer?.cancel();
      final limitSec = _acTimeAwaySeconds < 1 ? 5 : _acTimeAwaySeconds;
      _timeAwayTimer = Timer(Duration(seconds: limitSec), () {
        if (_isOffscreen && !_isLocked && !_isCompleted && mounted) {
          _reportViolation('time_away_timeout');
        }
      });
    }
  }

  void _handleAwayEnd() {
    final startedAt = _awayStartedAt;
    _awayStartedAt = null;
    _timeAwayTimer?.cancel();
    _timeAwayTimer = null;
    if (mounted && _isOffscreen) {
      setState(() => _isOffscreen = false);
    }
    // Cek durasi nyata saat kembali ke aplikasi (mengantisipasi OS menunda Timer di background)
    if (startedAt != null && _acAutoLock && _acMaxViolations > 1 && !_isLocked && !_isCompleted) {
      final limitSec = _acTimeAwaySeconds < 1 ? 5 : _acTimeAwaySeconds;
      if (DateTime.now().difference(startedAt).inSeconds >= limitSec) {
        _reportViolation('time_away_timeout');
      }
    }
  }

  Future<void> _reportViolation(String violationType) async {
    if (_sessionId <= 0 || _isLocked || _isCompleted || !_acEnabled) return;

    // Debounce 1000ms agar event lifecycle & window_blur tidak mengirim pelanggaran ganda
    // (kecuali time_away_timeout dan screen_capture yang selalu dilaporkan segera)
    final now = DateTime.now();
    if (violationType != 'time_away_timeout' &&
        violationType != 'screen_capture' &&
        _lastViolationSentAt != null &&
        now.difference(_lastViolationSentAt!).inMilliseconds < 1000) {
      return;
    }
    _lastViolationSentAt = now;

    try {
      final res = await CbtApiService.post(ApiEndpoints.cbtReportViolation, {
        'session_id': _sessionId,
        'violation_type': violationType,
        'details': 'Pelanggaran Mobile CBT terdeteksi: $violationType',
      });
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          final nextCount = int.tryParse('${decoded['lock_count']}') ?? (_lockCount + 1);
          if (decoded['is_locked'] == true) {
            setState(() {
              _isLocked = true;
              _isOffscreen = false;
              _lockCount = nextCount;
              _lockReason = decoded['lock_reason']?.toString();
            });
            _restartHeartbeatForCurrentState();
          } else {
            final msg = decoded['message']?.toString() ?? 'Peringatan pelanggaran ke-$nextCount/$_acMaxViolations!';
            setState(() {
              _lockCount = nextCount;
              _warningNotice = msg;
            });
            _warningClearTimer?.cancel();
            _warningClearTimer = Timer(const Duration(seconds: 8), () {
              if (mounted) setState(() => _warningNotice = null);
            });
            _showViolationWarningDialog(nextCount, msg);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _showViolationWarningDialog(int count, String message) async {
    if (!mounted || _isLocked || _isDialogOpen) return;
    _isDialogOpen = true;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 26),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Peringatan Anti-Kecurangan!',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 15.5, color: const Color(0xFFB45309)),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFFCD34D)),
              ),
              child: Text(
                'Pelanggaran ke-$count dari $_acMaxViolations',
                style: GoogleFonts.plusJakartaSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: const Color(0xFF92400E)),
              ),
            ),
            const SizedBox(height: 10),
            Text(message, style: GoogleFonts.plusJakartaSans(fontSize: 13, height: 1.45)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                '• Tetap di layar ujian hingga selesai.\n'
                '• Dilarang membuka aplikasi lain, panel notifikasi, atau split-screen.\n'
                '• Mencapai $_acMaxViolations pelanggaran akan mengunci ujian otomatis.',
                style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF78350F), height: 1.4),
              ),
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Saya Mengerti & Lanjutkan', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
    _isDialogOpen = false;
    if (_acFullscreen) {
      CbtSecurityService.enableExamMode(fullscreen: true, pinScreen: false);
    }
  }

  void _startCountdownTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isLocked || _isCompleted || _isSubmitting) return;
      if (_remainingSeconds <= 1) {
        _countdownTimer?.cancel();
        setState(() => _remainingSeconds = 0);
        _executeSubmitExam(isAutoTimeout: true);
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  void _startHeartbeatTimer() {
    _sendHeartbeat();
    _restartHeartbeatForCurrentState();
  }

  void _restartHeartbeatForCurrentState() {
    _heartbeatTimer?.cancel();
    final sec = _isLocked ? 3 : 10;
    _heartbeatTimer = Timer.periodic(Duration(seconds: sec), (_) => _sendHeartbeat());
  }

  Future<void> _sendHeartbeat() async {
    if (_sessionId <= 0 || _isCompleted || !mounted) return;
    final sw = Stopwatch()..start();
    try {
      final connQuality = _lastPingMs < 60 ? 'stabil' : (_lastPingMs < 180 ? 'sedang' : 'lemah');
      final detailedDevice = await CbtSecurityService.getDetailedDeviceInfo();
      final res = await CbtApiService.post(ApiEndpoints.cbtHeartbeat, {
        'session_id': _sessionId,
        'remaining_seconds': _remainingSeconds,
        'ping_ms': _lastPingMs,
        'connection_quality': connQuality,
        'device_info': detailedDevice,
        'browser_info': 'Cendekia CBT Mobile App',
      });
      sw.stop();
      final rtt = sw.elapsedMilliseconds.clamp(1, 9999);
      if (mounted) {
        setState(() => _lastPingMs = rtt);
      }
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && mounted) {
          final st = (decoded['status']?.toString() ?? '').toLowerCase();
          if (st == 'in_progress' && _isLocked) {
            setState(() {
              _isLocked = false;
              _lockReason = null;
              _unlockError = null;
            });
            _restartHeartbeatForCurrentState();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                backgroundColor: AppColors.success,
                content: Text('Pengawas telah membuka kunci ujian Anda. Silakan lanjutkan.'),
              ),
            );
          } else if (st == 'locked' && !_isLocked) {
            setState(() {
              _isLocked = true;
              _lockReason = decoded['lock_reason']?.toString();
              _lockCount = int.tryParse('${decoded['lock_count']}') ?? (_lockCount + 1);
            });
            _restartHeartbeatForCurrentState();
          } else if (st == 'submitted' && !_isCompleted) {
            setState(() => _isCompleted = true);
            await CbtSecurityService.disableExamMode();
            if (mounted) Navigator.pop(context);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _handleUnlockWithCode() async {
    final code = _unlockCodeCtrl.text.trim();
    if (code.isEmpty || _unlockingWithCode) return;
    setState(() {
      _unlockingWithCode = true;
      _unlockError = null;
    });
    try {
      final res = await CbtApiService.post(ApiEndpoints.cbtUnlockWithCode, {
        'session_id': _sessionId,
        'unlock_code': code,
      });
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true) {
        if (!mounted) return;
        setState(() {
          _isLocked = false;
          _lockReason = null;
          _unlockError = null;
          _unlockCodeCtrl.clear();
        });
        _restartHeartbeatForCurrentState();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(backgroundColor: AppColors.success, content: Text('Kode valid! Ujian berhasil dibuka.')),
        );
      } else {
        if (mounted) {
          setState(() {
            _unlockError = (decoded is Map<String, dynamic> ? decoded['detail']?.toString() : null) ??
                'Kode buka kunci salah atau tidak valid.';
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _unlockError = 'Gagal menghubungi server CBT ($e).');
    } finally {
      if (mounted) setState(() => _unlockingWithCode = false);
    }
  }

  Future<void> _selectOption(int qId, String optionKey) async {
    final prevDoubtful = _answers[qId]?['is_doubtful'] == true;
    setState(() {
      _answers[qId] = {'answer': optionKey, 'is_doubtful': prevDoubtful};
    });
    StorageService.saveCbtLastQuestion(widget.examId, widget.subjectId ?? 0, _currentIdx, qId);
    try {
      await CbtApiService.post(ApiEndpoints.cbtSaveAnswer, {
        'session_id': _sessionId,
        'question_id': qId,
        'student_answer': optionKey,
        'is_doubtful': prevDoubtful,
      });
    } catch (_) {}
  }

  Future<void> _toggleDoubtful(int qId) async {
    final currAns = _answers[qId]?['answer']?.toString() ?? '';
    final nextDoubt = !(_answers[qId]?['is_doubtful'] == true);
    setState(() {
      _answers[qId] = {'answer': currAns, 'is_doubtful': nextDoubt};
    });
    try {
      await CbtApiService.post(ApiEndpoints.cbtSaveAnswer, {
        'session_id': _sessionId,
        'question_id': qId,
        'student_answer': currAns,
        'is_doubtful': nextDoubt,
      });
    } catch (_) {}
  }

  void _goToQuestion(int idx) {
    if (idx < 0 || idx >= _questions.length) return;
    setState(() => _currentIdx = idx);
    final qId = int.tryParse('${_questions[idx]['id']}');
    StorageService.saveCbtLastQuestion(widget.examId, widget.subjectId ?? 0, idx, qId);
  }

  Future<void> _showQuestionNavigatorDialog() async {
    _isDialogOpen = true;
    final answeredCount = _answers.values.where((a) => (a['answer']?.toString().isNotEmpty ?? false)).length;
    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.of(ctx).size.height * 0.78),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                color: _indigoDark,
                child: Row(
                  children: [
                    const Icon(Icons.grid_view_rounded, color: Colors.white, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Daftar Nomor Soal ($answeredCount/${_questions.length})',
                        style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: GridView.builder(
                  padding: const EdgeInsets.all(14),
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.05,
                  ),
                  itemCount: _questions.length,
                  itemBuilder: (_, idx) {
                    final q = _questions[idx];
                    final qId = int.tryParse('${q['id']}') ?? -1;
                    final ans = _answers[qId];
                    final ansKey = ans?['answer']?.toString() ?? '';
                    final isAnswered = ansKey.isNotEmpty;
                    final isDoubt = ans?['is_doubtful'] == true;
                    final isCurrent = idx == _currentIdx;

                    // Ambil label huruf tampilan (A/B/C/D/E)
                    String displayBadge = ansKey;
                    final opts = q['options'];
                    if (isAnswered && opts is List) {
                      for (int i = 0; i < opts.length; i++) {
                        final o = opts[i];
                        if (o is Map && o['key']?.toString() == ansKey) {
                          displayBadge = o['display_key']?.toString() ?? String.fromCharCode(65 + i);
                          break;
                        }
                      }
                    }

                    Color bg = const Color(0xFFF1F5F9);
                    Color fg = const Color(0xFF334155);
                    Color border = const Color(0xFFCBD5E1);
                    if (isDoubt) {
                      bg = const Color(0xFFFBBF24);
                      fg = const Color(0xFF451A03);
                      border = const Color(0xFFD97706);
                    } else if (isAnswered) {
                      bg = _indigoPrimary;
                      fg = Colors.white;
                      border = _indigoPrimary;
                    }

                    return InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        _goToQuestion(idx);
                      },
                      borderRadius: BorderRadius.circular(11),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isCurrent ? const Color(0xFF1E1B4B) : border,
                                width: isCurrent ? 2.4 : 1.1,
                              ),
                            ),
                            child: Text(
                              '${idx + 1}',
                              style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w800, fontSize: 13, color: fg),
                            ),
                          ),
                          if (isAnswered && !isDoubt)
                            Positioned(
                              top: -4,
                              right: -4,
                              child: Container(
                                width: 17,
                                height: 17,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle),
                                child: Text(
                                  displayBadge,
                                  style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _legendDot(_indigoPrimary, 'Terjawab'),
                        _legendDot(const Color(0xFFFBBF24), 'Ragu-ragu'),
                        _legendDot(const Color(0xFFCBD5E1), 'Belum'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _confirmManualSubmit();
                        },
                        icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                        label: const Text('Selesai & Kumpulkan Ujian', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    _isDialogOpen = false;
  }

  Widget _legendDot(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 11, height: 11, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 5),
        Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
      ],
    );
  }

  Future<void> _confirmManualSubmit() async {
    final total = _questions.length;
    final answered = _answers.values.where((a) => (a['answer']?.toString().isNotEmpty ?? false)).length;
    final doubtful = _answers.values.where((a) => a['is_doubtful'] == true).length;
    final unanswered = (total - answered).clamp(0, total);
    final hasWarn = unanswered > 0 || doubtful > 0;

    _isDialogOpen = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasWarn ? Icons.warning_amber_rounded : Icons.task_alt_rounded,
                size: 42,
                color: hasWarn ? const Color(0xFFD97706) : const Color(0xFF059669),
              ),
              const SizedBox(height: 10),
              Text(
                'Konfirmasi Selesai Ujian',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w900, fontSize: 17),
              ),
              const SizedBox(height: 6),
              Text(
                'Periksa ringkasan jawaban Anda sebelum mengumpulkan:',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: _metricBox('$answered', 'Terjawab', const Color(0xFFECFDF5), const Color(0xFF047857))),
                  const SizedBox(width: 8),
                  Expanded(child: _metricBox('$doubtful', 'Ragu', const Color(0xFFFFFBEB), const Color(0xFFB45309))),
                  const SizedBox(width: 8),
                  Expanded(child: _metricBox('$unanswered', 'Kosong', const Color(0xFFFEF2F2), AppColors.danger)),
                ],
              ),
              if (hasWarn) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFCD34D)),
                  ),
                  child: Text(
                    'Masih terdapat soal kosong atau ditandai ragu-ragu. Setelah dikumpulkan, jawaban tidak dapat diubah lagi.',
                    style: GoogleFonts.plusJakartaSans(fontSize: 11.5, color: const Color(0xFF78350F)),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                      child: const Text('Periksa Lagi'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: hasWarn ? const Color(0xFFD97706) : const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Ya, Kumpulkan', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    _isDialogOpen = false;
    if (confirmed == true) {
      await _executeSubmitExam(isAutoTimeout: false);
    }
  }

  Widget _metricBox(String value, String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Text(value, style: GoogleFonts.plusJakartaSans(fontSize: 20, fontWeight: FontWeight.w900, color: fg)),
          Text(label, style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.bold, color: fg)),
        ],
      ),
    );
  }

  Future<void> _executeSubmitExam({required bool isAutoTimeout}) async {
    if (_isSubmitting || _isCompleted) return;
    setState(() => _isSubmitting = true);
    try {
      final res = await CbtApiService.post(ApiEndpoints.cbtSubmitExam, {'session_id': _sessionId});
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic> && decoded['success'] == true) {
        _isCompleted = true;
        _countdownTimer?.cancel();
        _heartbeatTimer?.cancel();
        _timeAwayTimer?.cancel();
        await CbtSecurityService.disableExamMode();
        await StorageService.clearCbtLastQuestion(widget.examId, widget.subjectId ?? 0);
        if (!mounted) return;
        await _showSubmissionResultDialog(decoded, isAutoTimeout: isAutoTimeout);
      } else {
        final msg = (decoded is Map<String, dynamic> ? decoded['detail']?.toString() : null) ?? 'Gagal mengumpulkan ujian.';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: AppColors.danger, content: Text(msg)));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppColors.danger, content: Text('Gagal mengirim jawaban: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _showSubmissionResultDialog(Map<String, dynamic> data, {required bool isAutoTimeout}) async {
    final score = data['score'];
    final totalCorrect = data['total_correct'];
    final totalQ = data['total_questions'] ?? _questions.length;
    final showExp = data['show_explanation'] == true;
    final reviewList = (data['review_questions'] is List)
        ? (data['review_questions'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.celebration_rounded, color: Color(0xFF059669), size: 46),
              const SizedBox(height: 10),
              Text(
                isAutoTimeout ? 'Waktu Habis • Ujian Dikumpulkan' : 'Ujian Berhasil Dikumpulkan!',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w900, fontSize: 17, color: const Color(0xFF065F46)),
              ),
              const SizedBox(height: 6),
              Text(
                'Lembar jawaban Anda telah tersimpan aman di server CBT.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(fontSize: 12.2, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              if (score != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Column(
                    children: [
                      Text('SKOR / NILAI ANDA', style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.w800, color: const Color(0xFF047857))),
                      const SizedBox(height: 4),
                      Text('$score', style: GoogleFonts.plusJakartaSans(fontSize: 36, fontWeight: FontWeight.w900, color: const Color(0xFF059669))),
                      Text(
                        'Benar ${totalCorrect ?? '-'} dari $totalQ butir soal',
                        style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F5F9),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    'Status: Selesai (Submitted). Nilai akan diumumkan oleh guru mata pelajaran / panitia ujian.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
              const SizedBox(height: 16),
              if (showExp && reviewList.isNotEmpty) ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _indigoPrimary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                    ),
                    onPressed: () => Navigator.pop(ctx, 'review'),
                    icon: const Icon(Icons.menu_book_rounded, size: 18),
                    label: const Text('Lihat Pembahasan Soal', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'done'),
                  child: const Text('Kembali ke Beranda Ujian', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (action == 'review' && reviewList.isNotEmpty && mounted) {
      await _showReviewModal(reviewList);
    }
    if (mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _showReviewModal(List<Map<String, dynamic>> reviewList) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: double.infinity,
          height: MediaQuery.of(ctx).size.height * 0.86,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                color: _indigoDark,
                child: Row(
                  children: [
                    const Icon(Icons.fact_check_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Review & Pembahasan (${reviewList.length} Soal)',
                        style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: reviewList.length,
                  itemBuilder: (_, idx) {
                    final rq = reviewList[idx];
                    final sAns = (rq['student_answer']?.toString() ?? '').trim().toUpperCase();
                    final cAns = (rq['correct_answer']?.toString() ?? '').trim().toUpperCase();
                    final isRight = sAns.isNotEmpty && sAns == cAns;
                    final exp = (rq['explanation']?.toString() ?? '').trim();

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F5F9),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Soal No. ${idx + 1}', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 12.5, color: _indigoDark)),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: sAns.isEmpty
                                      ? const Color(0xFFE2E8F0)
                                      : (isRight ? const Color(0xFFD1FAE5) : const Color(0xFFFFE4E6)),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  sAns.isEmpty ? 'Tidak Dijawab (Kunci: $cAns)' : (isRight ? 'Benar ($sAns)' : 'Salah ($sAns • Kunci: $cAns)'),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: sAns.isEmpty
                                        ? const Color(0xFF475569)
                                        : (isRight ? const Color(0xFF065F46) : const Color(0xFF9F1239)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          CbtHtmlContent(html: rq['question_text']?.toString() ?? rq['content']?.toString() ?? ''),
                          if (exp.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Pembahasan:', style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 11.5, color: const Color(0xFF92400E))),
                                  const SizedBox(height: 4),
                                  CbtHtmlContent(
                                    html: exp,
                                    baseStyle: GoogleFonts.plusJakartaSans(fontSize: 12, color: const Color(0xFF78350F), height: 1.45),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: _indigoPrimary, foregroundColor: Colors.white),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Selesai & Kembali', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTimer(int totalSec) {
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final hasQuestions = _questions.isNotEmpty && _currentIdx < _questions.length;
    final currentQ = hasQuestions ? _questions[_currentIdx] : null;
    final currentQId = currentQ != null ? (int.tryParse('${currentQ['id']}') ?? -1) : -1;
    final currentAns = _answers[currentQId]?['answer']?.toString() ?? '';
    final isDoubtful = _answers[currentQId]?['is_doubtful'] == true;
    final answeredCount = _answers.values.where((a) => (a['answer']?.toString().isNotEmpty ?? false)).length;
    final isLowTime = _remainingSeconds < 300;
    final qImageUrl = ApiEndpoints.resolveCbtMediaUrl(currentQ?['image_url']?.toString());
    final rawOptions = (currentQ?['options'] is List) ? (currentQ!['options'] as List) : const [];

    return PopScope(
      canPop: _isCompleted,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isCompleted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFFB45309),
              duration: Duration(seconds: 2),
              content: Text('Tombol kembali diblokir selama ujian berlangsung. Selesaikan & kumpulkan ujian terlebih dahulu.'),
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5F9),
        body: Stack(
          children: [
            SafeArea(
              child: Column(
                children: [
                  // Banner Peringatan Pelanggaran
                  if (_warningNotice != null && !_isLocked)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      color: const Color(0xFFD97706),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 17),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _warningNotice!,
                              style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                          InkWell(
                            onTap: () => setState(() => _warningNotice = null),
                            child: const Icon(Icons.close_rounded, color: Colors.white, size: 17),
                          ),
                        ],
                      ),
                    ),

                  // 1. HEADER BAR UJIAN
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [_indigoDark, _indigoPrimary]),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.shield_rounded, color: Colors.white, size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _subjectName,
                                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.textPrimary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '$_examTitle • ${_lastPingMs}ms',
                                style: GoogleFonts.plusJakartaSans(fontSize: 10.5, color: AppColors.textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (_acEnabled && !_isScreenPinned && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                          Tooltip(
                            message: 'Kunci Layar Ujian (Screen Pinning)',
                            child: InkWell(
                              onTap: () async {
                                final ok = await CbtSecurityService.requestScreenPinning();
                                if (ok && mounted) setState(() => _isScreenPinned = true);
                              },
                              borderRadius: BorderRadius.circular(9),
                              child: Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2F8),
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(color: const Color(0xFFD3DCEB)),
                                ),
                                child: const Icon(Icons.push_pin_outlined, size: 16, color: _indigoPrimary),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        // Countdown Timer
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: isLowTime ? AppColors.danger : const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.timer_outlined, color: Colors.white, size: 14),
                              const SizedBox(width: 5),
                              Text(
                                _formatTimer(_remainingSeconds),
                                style: GoogleFonts.jetBrainsMono(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 2. KONTEN SOAL AKTIF
                  Expanded(
                    child: !hasQuestions
                        ? const Center(child: Text('Tidak ada butir soal pada sesi ujian ini.'))
                        : SingleChildScrollView(
                            padding: const EdgeInsets.all(14),
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Header Soal & Ragu-ragu
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEEF2F8),
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                        child: Text(
                                          'Soal #${_currentIdx + 1} / ${_questions.length}',
                                          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800, fontSize: 12.5, color: _indigoDark),
                                        ),
                                      ),
                                      const Spacer(),
                                      InkWell(
                                        onTap: () => _toggleDoubtful(currentQId),
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: isDoubtful ? const Color(0xFFFBBF24) : const Color(0xFFFFFBEB),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: const Color(0xFFFCD34D)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                isDoubtful ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                                                size: 15,
                                                color: const Color(0xFF92400E),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Ragu-ragu',
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: const Color(0xFF92400E),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Divider(height: 22, color: Color(0xFFF1F5F9)),

                                  // Teks Pertanyaan (HTML + Non-Selectable Anti-Copy)
                                  CbtHtmlContent(
                                    html: currentQ!['content']?.toString() ?? currentQ['question_text']?.toString() ?? '',
                                    baseStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 14.2,
                                      height: 1.6,
                                      color: const Color(0xFF0F172A),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  if (qImageUrl.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Center(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(maxHeight: 240),
                                          child: Image.network(
                                            qImageUrl,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 18),

                                  // Daftar Opsi Jawaban
                                  ...List.generate(rawOptions.length, (oIdx) {
                                    final opt = rawOptions[oIdx];
                                    if (opt is! Map) return const SizedBox.shrink();
                                    final optKey = opt['key']?.toString() ?? String.fromCharCode(65 + oIdx);
                                    final displayLabel = opt['display_key']?.toString() ?? String.fromCharCode(65 + oIdx);
                                    final optText = opt['text']?.toString() ?? '';
                                    final optImg = ApiEndpoints.resolveCbtMediaUrl(opt['image_url']?.toString());
                                    final selected = currentAns == optKey;

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: InkWell(
                                        onTap: () => _selectOption(currentQId, optKey),
                                        borderRadius: BorderRadius.circular(14),
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 140),
                                          padding: const EdgeInsets.all(13),
                                          decoration: BoxDecoration(
                                            color: selected ? _indigoPrimary : const Color(0xFFF3F5F9),
                                            borderRadius: BorderRadius.circular(14),
                                            border: Border.all(
                                              color: selected ? _indigoPrimary : const Color(0xFFE2E8F0),
                                              width: selected ? 1.8 : 1,
                                            ),
                                          ),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Container(
                                                width: 30,
                                                height: 30,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  borderRadius: BorderRadius.circular(9),
                                                  border: Border.all(
                                                    color: selected ? Colors.white : const Color(0xFFCBD5E1),
                                                  ),
                                                ),
                                                child: Text(
                                                  displayLabel,
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 13,
                                                    color: selected ? _indigoPrimary : const Color(0xFF334155),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    CbtHtmlContent(
                                                      html: optText,
                                                      imageMaxHeight: 140,
                                                      baseStyle: GoogleFonts.plusJakartaSans(
                                                        fontSize: 13.5,
                                                        height: 1.45,
                                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                                        color: selected ? Colors.white : const Color(0xFF1E293B),
                                                      ),
                                                    ),
                                                    if (optImg.isNotEmpty) ...[
                                                      const SizedBox(height: 8),
                                                      ClipRRect(
                                                        borderRadius: BorderRadius.circular(8),
                                                        child: ConstrainedBox(
                                                          constraints: const BoxConstraints(maxHeight: 130),
                                                          child: Image.network(optImg, fit: BoxFit.contain),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ),
                  ),

                  // 3. FOOTER NAVIGASI SOAL
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _currentIdx > 0 ? () => _goToQuestion(_currentIdx - 1) : null,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            icon: const Icon(Icons.arrow_back_rounded, size: 17),
                            label: const Text('Prev', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _showQuestionNavigatorDialog,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _indigoDark,
                            side: const BorderSide(color: Color(0xFFD3DCEB)),
                            backgroundColor: const Color(0xFFEEF2F8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                          ),
                          icon: const Icon(Icons.grid_view_rounded, size: 17),
                          label: Text(
                            '$answeredCount/${_questions.length}',
                            style: GoogleFonts.jetBrainsMono(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _currentIdx < _questions.length - 1
                              ? ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _indigoPrimary,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                  ),
                                  onPressed: () => _goToQuestion(_currentIdx + 1),
                                  icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                                  label: const Text('Lanjut', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                                )
                              : ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF059669),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                  ),
                                  onPressed: _isSubmitting ? null : _confirmManualSubmit,
                                  icon: _isSubmitting
                                      ? const SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                        )
                                      : const Icon(Icons.check_rounded, size: 17),
                                  label: const Text('Kumpulkan', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // 4. BLACKOUT OVERLAY SAAT KELUAR DARI LAYAR UJIAN
            if (_isOffscreen && !_isLocked)
              Positioned.fill(
                child: Container(
                  color: const Color(0xF5020617),
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF43F5E).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFF43F5E).withValues(alpha: 0.45)),
                        ),
                        child: const Icon(Icons.shield_rounded, color: Color(0xFFFB7185), size: 42),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Layar Ujian Disembunyikan!',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Anda terdeteksi meninggalkan layar ujian. Segera kembali sebelum batas toleransi ($_acTimeAwaySeconds detik) habis.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(color: const Color(0xFFCBD5E1), fontSize: 13, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ),

            // 4B. SCREEN RECORDING / MIRRORING BLOCKER OVERLAY (KHUSUS iOS UIScreen.isCaptured)
            if (_isScreenCaptured && !_isLocked && !_isCompleted)
              Positioned.fill(
                child: Container(
                  color: const Color(0xFA020617),
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.videocam_off_rounded, color: Color(0xFFF43F5E), size: 62),
                      const SizedBox(height: 16),
                      Text(
                        'REKAM LAYAR TERDETEKSI!',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Perekaman layar atau Screen Mirroring dilarang selama ujian CBT berlangsung.\nMatikan fitur perekaman layar untuk membuka kembali soal. Pelanggaran ini telah dilaporkan ke pengawas.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(color: const Color(0xFFCBD5E1), fontSize: 13, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ),

            // 5. LOCKOUT OVERLAY (UJIAN TERKUNCI OLEH ANTI-CHEAT)
            if (_isLocked)
              Positioned.fill(
                child: Container(
                  color: const Color(0xFA020617),
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: SingleChildScrollView(
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 420),
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFFF43F5E).withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE11D48).withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: const Color(0xFFF43F5E).withValues(alpha: 0.45)),
                              ),
                              child: const Icon(Icons.lock_rounded, color: Color(0xFFFB7185), size: 38),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF43F5E).withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                'PELANGGARAN TERDETEKSI (KE-$_lockCount)',
                                style: GoogleFonts.plusJakartaSans(fontSize: 10.5, fontWeight: FontWeight.w800, color: const Color(0xFFFDA4AF)),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'UJIAN ANDA TERKUNCI!',
                              style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _lockReason ?? 'Terdeteksi meninggalkan aplikasi atau melanggar aturan ujian.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(color: const Color(0xFFCBD5E1), fontSize: 12.5, height: 1.45),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFF334155)),
                              ),
                              child: Text(
                                '1. Angkat tangan dan minta Kode Buka Kunci (6 digit) kepada Pengawas Ruangan.\n'
                                '2. Masukkan kode di bawah ini lalu tekan Buka Ujian, atau tunggu pengawas membuka dari panel pengawas.',
                                style: GoogleFonts.plusJakartaSans(color: const Color(0xFFE2E8F0), fontSize: 11.5, height: 1.45),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _unlockCodeCtrl,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              maxLength: 8,
                              style: GoogleFonts.jetBrainsMono(
                                color: const Color(0xFFFCD34D),
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 4,
                              ),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: 'KODE 6 DIGIT',
                                hintStyle: GoogleFonts.jetBrainsMono(color: const Color(0xFF64748B), fontSize: 15, letterSpacing: 2),
                                filled: true,
                                fillColor: const Color(0xFF1E293B),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFF475569)),
                                ),
                              ),
                              onChanged: (_) {
                                if (_unlockError != null) setState(() => _unlockError = null);
                              },
                            ),
                            if (_unlockError != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _unlockError!,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(color: const Color(0xFFFDA4AF), fontSize: 11.5, fontWeight: FontWeight.w600),
                              ),
                            ],
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              height: 45,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF059669),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onPressed: _unlockingWithCode ? null : _handleUnlockWithCode,
                                icon: _unlockingWithCode
                                    ? const SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lock_open_rounded, size: 19),
                                label: Text(
                                  _unlockingWithCode ? 'Memeriksa Kode...' : 'Buka Kunci Ujian',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Memeriksa status pembukaan dari pengawas otomatis tiap 3 detik...',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.jetBrainsMono(color: const Color(0xFF94A3B8), fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
