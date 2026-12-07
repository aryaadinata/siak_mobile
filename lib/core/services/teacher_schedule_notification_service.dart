import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../constants/api_endpoints.dart';
import 'api_service.dart';
import 'storage_service.dart';

class TeacherReminderState {
  final bool enabled;
  final int leadMinutes;
  final int scheduledCount;
  final bool exactAlarmGranted;
  final bool permissionGranted;
  final String? lastSyncIso;

  const TeacherReminderState({
    this.enabled = true,
    this.leadMinutes = 10,
    this.scheduledCount = 0,
    this.exactAlarmGranted = false,
    this.permissionGranted = true,
    this.lastSyncIso,
  });
}

class TeacherJournalReminderState {
  final bool enabled;
  final int afterMinutes; // Menit setelah sesi mengajar selesai (0, 5, 10, 15, 30)
  final bool dailyRecapEnabled; // Rekap sore jam 15:00 di setiap hari mengajar
  final int scheduledCount;
  final bool exactAlarmGranted;
  final bool permissionGranted;
  final String? lastSyncIso;

  const TeacherJournalReminderState({
    this.enabled = true,
    this.afterMinutes = 10,
    this.dailyRecapEnabled = true,
    this.scheduledCount = 0,
    this.exactAlarmGranted = false,
    this.permissionGranted = true,
    this.lastSyncIso,
  });
}

class _MergedTeachingSlot {
  final int weekday; // 1 = Senin .. 7 = Minggu
  final String dayName;
  final int startTotalMinutes;
  int endTotalMinutes;
  final String startTimeStr;
  String endTimeStr;
  final String subject;
  final String className;
  final String room;

  _MergedTeachingSlot({
    required this.weekday,
    required this.dayName,
    required this.startTotalMinutes,
    required this.endTotalMinutes,
    required this.startTimeStr,
    required this.endTimeStr,
    required this.subject,
    required this.className,
    required this.room,
  });
}

/// Layanan Notifikasi Pengingat Jadwal Mengajar Guru (Local Scheduled Notifications).
/// - 0% beban ke server SIAK saat waktu mengajar tiba (dijadwalkan lokal di sistem OS).
/// - Tetap berbunyi walaupun aplikasi ditutup total, layar mati, offline, atau setelah HP restart.
class TeacherScheduleNotificationService {
  static const String _channelId = 'teacher_teaching_schedule_v1';
  static const String _channelName = 'Jadwal Mengajar Guru';
  static const String _channelDesc = 'Pengingat otomatis sebelum jam mengajar guru dimulai.';

  static const String _journalChannelId = 'teacher_journal_reminder_v1';
  static const String _journalChannelName = 'Pengingat Jurnal Mengajar';
  static const String _journalChannelDesc = 'Pengingat otomatis untuk melengkapi jurnal KBM setelah sesi mengajar selesai.';

  static const String _prefEnabledKey = 'teacher_sched_notif_enabled';
  static const String _prefLeadMinutesKey = 'teacher_sched_notif_lead_minutes';
  static const String _prefScheduledIdsKey = 'teacher_sched_notif_ids';
  static const String _prefScheduledCountKey = 'teacher_sched_notif_count';
  static const String _prefLastSyncKey = 'teacher_sched_notif_last_sync';

  static const String _prefJournalEnabledKey = 'teacher_journal_notif_enabled';
  static const String _prefJournalAfterMinKey = 'teacher_journal_notif_after_min';
  static const String _prefJournalDailyRecapKey = 'teacher_journal_notif_daily_recap';
  static const String _prefJournalIdsKey = 'teacher_journal_notif_ids';
  static const String _prefJournalCountKey = 'teacher_journal_notif_count';
  static const String _prefJournalLastSyncKey = 'teacher_journal_notif_last_sync';

  static const int _baseNotifId = 20000;
  static const int _testNotifId = 20999;

  static const int _journalBaseNotifId = 21000;
  static const int _journalRecapBaseId = 21500;
  static const int _journalTestNotifId = 21999;

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static bool get _isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  static void _configureLocalTimezone() {
    tz_data.initializeTimeZones();
    final offset = DateTime.now().timeZoneOffset;
    String tzName;
    if (offset.inMinutes == 7 * 60) {
      tzName = 'Asia/Jakarta';
    } else if (offset.inMinutes == 8 * 60) {
      tzName = 'Asia/Makassar';
    } else if (offset.inMinutes == 9 * 60) {
      tzName = 'Asia/Jayapura';
    } else {
      tzName = 'UTC';
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (final entry in tz.timeZoneDatabase.locations.entries) {
        try {
          if (entry.value.timeZone(nowMs).offset == offset) {
            tzName = entry.key;
            break;
          }
        } catch (_) {}
      }
    }
    try {
      tz.setLocalLocation(tz.getLocation(tzName));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
  }

  static Future<void> initialize() async {
    if (_initialized || !_isSupportedPlatform) return;
    try {
      _configureLocalTimezone();

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
        macOS: darwinInit,
      );

      await _plugin.initialize(settings: initSettings);
      _initialized = true;
    } on MissingPluginException {
      // Aman bila Hot Restart dilakukan sebelum rebuild native
    } catch (_) {}
  }

  static Future<bool> requestPermission() async {
    if (!_isSupportedPlatform) return false;
    await initialize();
    if (!_initialized) return false;

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidImpl = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        if (androidImpl == null) return false;
        final granted = await androidImpl.requestNotificationsPermission();
        if (granted != null) return granted;
        return (await androidImpl.areNotificationsEnabled()) ?? true;
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosImpl = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        return (await iosImpl?.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            )) ??
            false;
      } else if (defaultTargetPlatform == TargetPlatform.macOS) {
        final macImpl = _plugin.resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin>();
        return (await macImpl?.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            )) ??
            false;
      }
    } catch (_) {}
    return false;
  }

  static Future<bool> requestExactAlarmPermission() async {
    if (!_isSupportedPlatform || defaultTargetPlatform != TargetPlatform.android) {
      return true;
    }
    await initialize();
    if (!_initialized) return false;
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final res = await androidImpl?.requestExactAlarmsPermission();
      return res ?? (await androidImpl?.canScheduleExactNotifications()) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<TeacherReminderState> loadState() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefEnabledKey) ?? true;
    final leadMinutes = prefs.getInt(_prefLeadMinutesKey) ?? 10;
    final count = prefs.getInt(_prefScheduledCountKey) ?? 0;
    final lastSync = prefs.getString(_prefLastSyncKey);

    bool exactGranted = true;
    bool permGranted = true;
    if (_isSupportedPlatform && _initialized) {
      try {
        if (defaultTargetPlatform == TargetPlatform.android) {
          final androidImpl = _plugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
          permGranted = (await androidImpl?.areNotificationsEnabled()) ?? true;
          exactGranted = (await androidImpl?.canScheduleExactNotifications()) ?? false;
        }
      } catch (_) {}
    }

    return TeacherReminderState(
      enabled: enabled,
      leadMinutes: leadMinutes,
      scheduledCount: count,
      exactAlarmGranted: exactGranted,
      permissionGranted: permGranted,
      lastSyncIso: lastSync,
    );
  }

  static Future<void> savePreferences({
    bool? enabled,
    int? leadMinutes,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (enabled != null) {
      await prefs.setBool(_prefEnabledKey, enabled);
    }
    if (leadMinutes != null) {
      await prefs.setInt(_prefLeadMinutesKey, leadMinutes);
    }
  }

  /// Hapus seluruh alarm notifikasi guru (jadwal masuk + pengingat isi jurnal — dipakai saat logout)
  static Future<void> cancelAllTeacherReminders() async {
    await _cancelTeachingScheduleOnly();
    await cancelAllJournalReminders();
  }

  static Future<void> _cancelTeachingScheduleOnly() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(_prefScheduledIdsKey) ?? const [];

    if (_isSupportedPlatform) {
      await initialize();
      if (_initialized) {
        for (final rawId in savedIds) {
          final id = int.tryParse(rawId);
          if (id != null) {
            try {
              await _plugin.cancel(id: id);
            } catch (_) {}
          }
        }
        try {
          final pending = await _plugin.pendingNotificationRequests();
          for (final p in pending) {
            if (p.id >= _baseNotifId && p.id < _testNotifId) {
              await _plugin.cancel(id: p.id);
            }
          }
        } catch (_) {}
      }
    }

    await prefs.remove(_prefScheduledIdsKey);
    await prefs.setInt(_prefScheduledCountKey, 0);
  }

  /// Hapus seluruh alarm khusus Pengingat Isi Jurnal Mengajar (rentang ID 21000–21999)
  static Future<void> cancelAllJournalReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(_prefJournalIdsKey) ?? const [];

    if (_isSupportedPlatform) {
      await initialize();
      if (_initialized) {
        for (final rawId in savedIds) {
          final id = int.tryParse(rawId);
          if (id != null) {
            try {
              await _plugin.cancel(id: id);
            } catch (_) {}
          }
        }
        try {
          final pending = await _plugin.pendingNotificationRequests();
          for (final p in pending) {
            if (p.id >= _journalBaseNotifId && p.id < _journalTestNotifId) {
              await _plugin.cancel(id: p.id);
            }
          }
        } catch (_) {}
      }
    }

    await prefs.remove(_prefJournalIdsKey);
    await prefs.setInt(_prefJournalCountKey, 0);
  }

  static Future<TeacherJournalReminderState> loadJournalState() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefJournalEnabledKey) ?? true;
    final afterMin = prefs.getInt(_prefJournalAfterMinKey) ?? 10;
    final dailyRecap = prefs.getBool(_prefJournalDailyRecapKey) ?? true;
    final count = prefs.getInt(_prefJournalCountKey) ?? 0;
    final lastSync = prefs.getString(_prefJournalLastSyncKey);

    bool permGranted = true;
    bool exactGranted = false;
    if (_isSupportedPlatform) {
      await initialize();
      if (_initialized && defaultTargetPlatform == TargetPlatform.android) {
        try {
          final androidImpl = _plugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
          permGranted = (await androidImpl?.areNotificationsEnabled()) ?? true;
          exactGranted = (await androidImpl?.canScheduleExactNotifications()) ?? false;
        } catch (_) {}
      }
    }

    return TeacherJournalReminderState(
      enabled: enabled,
      afterMinutes: afterMin,
      dailyRecapEnabled: dailyRecap,
      scheduledCount: count,
      exactAlarmGranted: exactGranted,
      permissionGranted: permGranted,
      lastSyncIso: lastSync,
    );
  }

  static Future<void> saveJournalPreferences({
    bool? enabled,
    int? afterMinutes,
    bool? dailyRecapEnabled,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (enabled != null) {
      await prefs.setBool(_prefJournalEnabledKey, enabled);
    }
    if (afterMinutes != null) {
      await prefs.setInt(_prefJournalAfterMinKey, afterMinutes);
    }
    if (dailyRecapEnabled != null) {
      await prefs.setBool(_prefJournalDailyRecapKey, dailyRecapEnabled);
    }
  }

  static Future<bool> _fetchIsFullDaySchool() async {
    try {
      final res = await ApiService.get(ApiEndpoints.schoolProfile)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final pbmType = (decoded['pbm_type']?.toString() ?? 'full_day').trim().toLowerCase();
          return pbmType != 'non_full_day';
        }
      }
    } catch (_) {}
    return true;
  }

  /// Ambil jadwal terbaru guru & jenis KBM sekolah (full_day vs non_full_day) lalu jadwalkan notifikasi mingguan.
  static Future<TeacherReminderState> syncFromServer({
    bool requestPermissionIfNeeded = false,
  }) async {
    try {
      final user = await StorageService.getUser();
      final role = (user?['role']?.toString() ?? '').toLowerCase();
      final teacherType = (user?['teacher_type']?.toString() ?? '').toLowerCase();
      final isTeacher = role == 'teacher' || role == 'guru' || role == 'staff';
      final teacherId = user?['id']?.toString() ?? '';

      if (!isTeacher || teacherId.isEmpty || teacherType == 'guru_bk') {
        await cancelAllTeacherReminders();
        return await loadState();
      }

      final results = await Future.wait<dynamic>([
        ApiService.get(ApiEndpoints.teacherLessons(teacherId))
            .timeout(const Duration(seconds: 10)),
        _fetchIsFullDaySchool(),
      ]);

      final res = results[0];
      final isFullDay = results[1] == true;
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          final lessons = decoded.whereType<Map<String, dynamic>>().toList();
          final schedState = await syncWithLessons(
            lessons,
            isFullDay: isFullDay,
            requestPermissionIfNeeded: requestPermissionIfNeeded,
          );
          // Sinkronkan juga pengingat isi jurnal mengajar dari daftar jadwal yang sama (0 request tambahan)
          await syncJournalWithLessons(
            lessons,
            isFullDay: isFullDay,
            requestPermissionIfNeeded: false,
          );
          return schedState;
        }
      }
    } catch (_) {}
    return loadState();
  }

  /// Jadwalkan ulang seluruh alarm notifikasi mingguan dari daftar jadwal yang sudah dimuat.
  static Future<TeacherReminderState> syncWithLessons(
    List<Map<String, dynamic>> lessons, {
    bool? isFullDay,
    bool requestPermissionIfNeeded = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefEnabledKey) ?? true;
    final leadMinutes = prefs.getInt(_prefLeadMinutesKey) ?? 10;

    if (!enabled) {
      await _cancelTeachingScheduleOnly();
      return loadState();
    }

    if (!_isSupportedPlatform) {
      return loadState();
    }

    await initialize();
    if (!_initialized) {
      return loadState();
    }

    if (requestPermissionIfNeeded) {
      final granted = await requestPermission();
      if (!granted) {
        return loadState();
      }
    }

    await _cancelTeachingScheduleOnly();

    final effectiveFullDay = isFullDay ?? await _fetchIsFullDaySchool();
    final mergedSlots = _buildMergedSlots(lessons, isFullDay: effectiveFullDay);
    if (mergedSlots.isEmpty) {
      await prefs.setInt(_prefScheduledCountKey, 0);
      await prefs.setString(_prefLastSyncKey, DateTime.now().toIso8601String());
      return loadState();
    }

    AndroidScheduleMode scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final androidImpl = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        final canExact = (await androidImpl?.canScheduleExactNotifications()) ?? false;
        if (canExact) {
          scheduleMode = AndroidScheduleMode.exactAllowWhileIdle;
        }
      } catch (_) {}
    }

    final scheduledIds = <String>[];
    int scheduledCount = 0;

    for (int i = 0; i < mergedSlots.length && i < 200; i++) {
      final slot = mergedSlots[i];
      final notifId = _baseNotifId + i;
      final scheduledDate = _nextWeeklyNotificationDate(
        weekday: slot.weekday,
        startTotalMinutes: slot.startTotalMinutes,
        leadMinutes: leadMinutes,
      );

      final title = leadMinutes <= 0
          ? 'Waktunya Mengajar • ${slot.subject}'
          : '$leadMinutes Menit Lagi Mengajar • ${slot.subject}';
      final roomPart = (slot.room.isNotEmpty && slot.room != '-' && slot.room != slot.className)
          ? ' • Ruang ${slot.room}'
          : '';
      final body = 'Kelas ${slot.className} (${slot.startTimeStr} - ${slot.endTimeStr})$roomPart';

      final details = _buildNotificationDetails(body: body);

      try {
        await _plugin.zonedSchedule(
          id: notifId,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: details,
          androidScheduleMode: scheduleMode,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: 'teacher_schedule:${slot.dayName}:${slot.startTimeStr}:${slot.className}',
        );
        scheduledIds.add('$notifId');
        scheduledCount++;
      } on PlatformException {
        // Fallback ke mode inexact jika OS menolak exact alarm
        if (scheduleMode != AndroidScheduleMode.inexactAllowWhileIdle) {
          try {
            await _plugin.zonedSchedule(
              id: notifId,
              title: title,
              body: body,
              scheduledDate: scheduledDate,
              notificationDetails: details,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
              payload: 'teacher_schedule:${slot.dayName}:${slot.startTimeStr}:${slot.className}',
            );
            scheduledIds.add('$notifId');
            scheduledCount++;
          } catch (_) {}
        }
      } catch (_) {}
    }

    await prefs.setStringList(_prefScheduledIdsKey, scheduledIds);
    await prefs.setInt(_prefScheduledCountKey, scheduledCount);
    await prefs.setString(_prefLastSyncKey, DateTime.now().toIso8601String());

    return loadState();
  }

  /// Kirim notifikasi uji coba langsung agar guru dapat mengetes bunyi & banner di HP.
  static Future<bool> sendTestNotification({
    String? sampleSubject,
    String? sampleClass,
    String? sampleTime,
  }) async {
    if (!_isSupportedPlatform) return false;
    await initialize();
    if (!_initialized) return false;

    final granted = await requestPermission();
    if (!granted) return false;

    final prefs = await SharedPreferences.getInstance();
    final leadMinutes = prefs.getInt(_prefLeadMinutesKey) ?? 10;

    final subject = (sampleSubject?.trim().isNotEmpty == true) ? sampleSubject!.trim() : 'Matematika';
    final kelas = (sampleClass?.trim().isNotEmpty == true) ? sampleClass!.trim() : 'X1';
    final jam = (sampleTime?.trim().isNotEmpty == true) ? sampleTime!.trim() : '08:00 - 09:30';

    final title = leadMinutes <= 0
        ? 'Waktunya Mengajar • $subject'
        : '$leadMinutes Menit Lagi Mengajar • $subject';
    final body = 'Kelas $kelas ($jam) • Ini adalah notifikasi uji coba pengingat jadwal mengajar.';

    try {
      await _plugin.show(
        id: _testNotifId,
        title: title,
        body: body,
        notificationDetails: _buildNotificationDetails(body: body),
        payload: 'teacher_schedule_test',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static NotificationDetails _buildNotificationDetails({required String body}) {
    final androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      styleInformation: BigTextStyleInformation(body),
      category: AndroidNotificationCategory.reminder,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    return NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );
  }

  static int? _parseWeekday(String rawDay) {
    switch (rawDay.trim().toLowerCase()) {
      case 'senin':
      case 'monday':
      case 'mon':
        return DateTime.monday;
      case 'selasa':
      case 'tuesday':
      case 'tue':
        return DateTime.tuesday;
      case 'rabu':
      case 'wednesday':
      case 'wed':
        return DateTime.wednesday;
      case 'kamis':
      case 'thursday':
      case 'thu':
        return DateTime.thursday;
      case 'jumat':
      case "jum'at":
      case 'friday':
      case 'fri':
        return DateTime.friday;
      case 'sabtu':
      case 'saturday':
      case 'sat':
        return DateTime.saturday;
      case 'minggu':
      case 'ahad':
      case 'sunday':
      case 'sun':
        return DateTime.sunday;
      default:
        return null;
    }
  }

  static int? _parseTimeToMinutes(String raw) {
    final cleaned = raw.trim().replaceAll('.', ':');
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(cleaned);
    if (match == null) return null;
    final h = int.tryParse(match.group(1)!);
    final m = int.tryParse(match.group(2)!);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
    return h * 60 + m;
  }

  static String _formatMinutes(int totalMin) {
    final clamped = totalMin.clamp(0, 23 * 60 + 59);
    final h = (clamped ~/ 60).toString().padLeft(2, '0');
    final m = (clamped % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Gabungkan jam pelajaran berurutan untuk mapel & kelas yang sama pada hari yang sama
  /// agar guru tidak mendapat notifikasi dobel di tengah-tengah satu sesi kelas.
  static List<_MergedTeachingSlot> _buildMergedSlots(
    List<Map<String, dynamic>> lessons, {
    bool isFullDay = true,
  }) {
    final parsed = <_MergedTeachingSlot>[];
    for (final item in lessons) {
      final dayName = (item['day']?.toString() ?? '').trim();
      final weekday = _parseWeekday(dayName);
      final startRaw = (item['start_time']?.toString() ?? '').trim();
      final endRaw = (item['end_time']?.toString() ?? '').trim();
      final startMin = _parseTimeToMinutes(startRaw);
      if (weekday == null || startMin == null) continue;
      if (weekday == DateTime.sunday) continue;
      if (isFullDay && weekday == DateTime.saturday) continue;

      final endMin = _parseTimeToMinutes(endRaw) ?? (startMin + 45);
      final subject = (item['subject_name']?.toString().trim().isNotEmpty == true)
          ? item['subject_name'].toString().trim()
          : (item['subject']?.toString().trim().isNotEmpty == true
              ? item['subject'].toString().trim()
              : (item['name']?.toString().trim() ?? 'Mata Pelajaran'));
      final className = (item['class_name']?.toString().trim().isNotEmpty == true)
          ? item['class_name'].toString().trim()
          : (item['class']?.toString().trim() ?? '-');
      final room = (item['room']?.toString() ?? '').trim();

      parsed.add(
        _MergedTeachingSlot(
          weekday: weekday,
          dayName: dayName,
          startTotalMinutes: startMin,
          endTotalMinutes: endMin,
          startTimeStr: _formatMinutes(startMin),
          endTimeStr: _formatMinutes(endMin),
          subject: subject,
          className: className,
          room: room,
        ),
      );
    }

    parsed.sort((a, b) {
      final d = a.weekday.compareTo(b.weekday);
      if (d != 0) return d;
      final t = a.startTotalMinutes.compareTo(b.startTotalMinutes);
      if (t != 0) return t;
      return a.className.compareTo(b.className);
    });

    final merged = <_MergedTeachingSlot>[];
    for (final slot in parsed) {
      if (merged.isNotEmpty) {
        final prev = merged.last;
        final sameGroup = prev.weekday == slot.weekday &&
            prev.subject.toLowerCase() == slot.subject.toLowerCase() &&
            prev.className.toLowerCase() == slot.className.toLowerCase();

        // Duplikat persis atau jam bersambung langsung (<= 2 menit jeda)
        if (sameGroup &&
            (prev.startTotalMinutes == slot.startTotalMinutes ||
                (slot.startTotalMinutes >= prev.startTotalMinutes &&
                    slot.startTotalMinutes <= prev.endTotalMinutes + 2))) {
          if (slot.endTotalMinutes > prev.endTotalMinutes) {
            prev.endTotalMinutes = slot.endTotalMinutes;
            prev.endTimeStr = slot.endTimeStr;
          }
          continue;
        }
      }
      merged.add(slot);
    }
    return merged;
  }

  static tz.TZDateTime _nextWeeklyNotificationDate({
    required int weekday,
    required int startTotalMinutes,
    required int leadMinutes,
  }) {
    int targetWeekday = weekday;
    int targetMin = startTotalMinutes - leadMinutes;
    while (targetMin < 0) {
      targetMin += 24 * 60;
      targetWeekday = targetWeekday == DateTime.monday ? DateTime.sunday : targetWeekday - 1;
    }

    final hour = targetMin ~/ 60;
    final minute = targetMin % 60;
    final now = tz.TZDateTime.now(tz.local);

    var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    int daysUntil = (targetWeekday - scheduled.weekday) % 7;
    if (daysUntil < 0) daysUntil += 7;
    scheduled = scheduled.add(Duration(days: daysUntil));

    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 7));
    }
    return scheduled;
  }

  // =========================================================================
  // PENGINGAT ISI JURNAL MENGAJAR GURU (OPSI 2 — 0% BEBAN SERVER)
  // =========================================================================

  /// Ambil jadwal guru & mode KBM dari server lalu sinkronkan alarm pengingat isi jurnal.
  static Future<TeacherJournalReminderState> syncJournalFromServer({
    bool requestPermissionIfNeeded = false,
  }) async {
    try {
      final user = await StorageService.getUser();
      final role = (user?['role']?.toString() ?? '').toLowerCase();
      final teacherType = (user?['teacher_type']?.toString() ?? '').toLowerCase();
      final isTeacher = role == 'teacher' || role == 'guru' || role == 'staff';
      final teacherId = user?['id']?.toString() ?? '';

      if (!isTeacher || teacherId.isEmpty || teacherType == 'guru_bk') {
        await cancelAllJournalReminders();
        return await loadJournalState();
      }

      final results = await Future.wait<dynamic>([
        ApiService.get(ApiEndpoints.teacherLessons(teacherId))
            .timeout(const Duration(seconds: 10)),
        _fetchIsFullDaySchool(),
      ]);

      final res = results[0];
      final isFullDay = results[1] == true;
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          final lessons = decoded.whereType<Map<String, dynamic>>().toList();
          return await syncJournalWithLessons(
            lessons,
            isFullDay: isFullDay,
            requestPermissionIfNeeded: requestPermissionIfNeeded,
          );
        }
      }
    } catch (_) {}
    return loadJournalState();
  }

  /// Jadwalkan ulang alarm pengingat isi jurnal (setelah sesi mengajar selesai + rekap sore 15:00).
  static Future<TeacherJournalReminderState> syncJournalWithLessons(
    List<Map<String, dynamic>> lessons, {
    bool? isFullDay,
    bool requestPermissionIfNeeded = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefJournalEnabledKey) ?? true;
    final afterMinutes = prefs.getInt(_prefJournalAfterMinKey) ?? 10;
    final dailyRecap = prefs.getBool(_prefJournalDailyRecapKey) ?? true;

    if (!enabled) {
      await cancelAllJournalReminders();
      return loadJournalState();
    }

    if (!_isSupportedPlatform) {
      return loadJournalState();
    }

    await initialize();
    if (!_initialized) {
      return loadJournalState();
    }

    if (requestPermissionIfNeeded) {
      final granted = await requestPermission();
      if (!granted) return loadJournalState();
    }

    await cancelAllJournalReminders();

    final effectiveFullDay = isFullDay ?? await _fetchIsFullDaySchool();
    final mergedSlots = _buildMergedSlots(lessons, isFullDay: effectiveFullDay);
    if (mergedSlots.isEmpty) {
      await prefs.setInt(_prefJournalCountKey, 0);
      await prefs.setString(_prefJournalLastSyncKey, DateTime.now().toIso8601String());
      return loadJournalState();
    }

    AndroidScheduleMode scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final androidImpl = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        if ((await androidImpl?.canScheduleExactNotifications()) == true) {
          scheduleMode = AndroidScheduleMode.exactAllowWhileIdle;
        }
      } catch (_) {}
    }

    final scheduledIds = <String>[];
    int scheduledCount = 0;

    // 1. Pengingat per sesi selesai mengajar
    for (int i = 0; i < mergedSlots.length && i < 200; i++) {
      final slot = mergedSlots[i];
      final notifId = _journalBaseNotifId + i;
      final scheduledDate = _nextWeeklyAfterEndDate(
        weekday: slot.weekday,
        endTotalMinutes: slot.endTotalMinutes,
        afterMinutes: afterMinutes,
      );

      final title = 'Jangan Lupa Isi Jurnal • ${slot.subject}';
      final body =
          'Sesi Kelas ${slot.className} (${slot.startTimeStr} - ${slot.endTimeStr}) telah selesai. Lengkapi jurnal KBM & presensi hari ini.';
      final details = _buildJournalNotificationDetails(body: body);

      final ok = await _scheduleWeeklySafe(
        id: notifId,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        details: details,
        scheduleMode: scheduleMode,
        payload: 'teacher_journal:${slot.dayName}:${slot.endTimeStr}:${slot.className}',
      );
      if (ok) {
        scheduledIds.add('$notifId');
        scheduledCount++;
      }
    }

    // 2. Pengingat rekap harian pukul 15:00 di setiap hari mengajar guru
    if (dailyRecap) {
      final slotsByWeekday = <int, List<_MergedTeachingSlot>>{};
      for (final s in mergedSlots) {
        slotsByWeekday.putIfAbsent(s.weekday, () => []).add(s);
      }

      for (final entry in slotsByWeekday.entries) {
        final weekday = entry.key;
        final daySlots = entry.value;
        final dayName = daySlots.first.dayName;
        final notifId = _journalRecapBaseId + weekday;
        final scheduledDate = _nextWeeklyAfterEndDate(
          weekday: weekday,
          endTotalMinutes: 15 * 60, // 15:00
          afterMinutes: 0,
        );

        final title = 'Rekap Jurnal Mengajar • Hari $dayName';
        final body =
            'Pastikan seluruh ${daySlots.length} sesi mengajar hari $dayName sudah dilengkapi dokumentasi jurnal KBM dan presensi kelasnya.';
        final details = _buildJournalNotificationDetails(body: body);

        final ok = await _scheduleWeeklySafe(
          id: notifId,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          details: details,
          scheduleMode: scheduleMode,
          payload: 'teacher_journal_recap:$dayName',
        );
        if (ok) {
          scheduledIds.add('$notifId');
          scheduledCount++;
        }
      }
    }

    await prefs.setStringList(_prefJournalIdsKey, scheduledIds);
    await prefs.setInt(_prefJournalCountKey, scheduledCount);
    await prefs.setString(_prefJournalLastSyncKey, DateTime.now().toIso8601String());

    return loadJournalState();
  }

  /// Kirim notifikasi uji coba Pengingat Isi Jurnal Mengajar.
  static Future<bool> sendJournalTestNotification({
    String? sampleSubject,
    String? sampleClass,
    String? sampleTime,
  }) async {
    if (!_isSupportedPlatform) return false;
    await initialize();
    if (!_initialized) return false;

    final granted = await requestPermission();
    if (!granted) return false;

    final subject = (sampleSubject?.trim().isNotEmpty == true) ? sampleSubject!.trim() : 'Matematika';
    final kelas = (sampleClass?.trim().isNotEmpty == true) ? sampleClass!.trim() : 'X1';
    final jam = (sampleTime?.trim().isNotEmpty == true) ? sampleTime!.trim() : '08:00 - 09:30';
    final body =
        'Sesi Kelas $kelas ($jam) telah selesai. Lengkapi jurnal KBM & presensi hari ini (Notifikasi Uji Coba).';

    try {
      await _plugin.show(
        id: _journalTestNotifId,
        title: 'Jangan Lupa Isi Jurnal • $subject',
        body: body,
        notificationDetails: _buildJournalNotificationDetails(body: body),
        payload: 'teacher_journal_test',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _scheduleWeeklySafe({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails details,
    required AndroidScheduleMode scheduleMode,
    required String payload,
  }) async {
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: scheduleMode,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: payload,
      );
      return true;
    } on PlatformException {
      if (scheduleMode != AndroidScheduleMode.inexactAllowWhileIdle) {
        try {
          await _plugin.zonedSchedule(
            id: id,
            title: title,
            body: body,
            scheduledDate: scheduledDate,
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
            payload: payload,
          );
          return true;
        } catch (_) {}
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static NotificationDetails _buildJournalNotificationDetails({required String body}) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _journalChannelId,
        _journalChannelName,
        channelDescription: _journalChannelDesc,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.reminder,
        styleInformation: BigTextStyleInformation(body),
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
      macOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  static tz.TZDateTime _nextWeeklyAfterEndDate({
    required int weekday,
    required int endTotalMinutes,
    required int afterMinutes,
  }) {
    int targetWeekday = weekday;
    int targetMin = endTotalMinutes + afterMinutes;
    while (targetMin >= 24 * 60) {
      targetMin -= 24 * 60;
      targetWeekday = targetWeekday == DateTime.sunday ? DateTime.monday : targetWeekday + 1;
    }

    final hour = targetMin ~/ 60;
    final minute = targetMin % 60;
    final now = tz.TZDateTime.now(tz.local);

    var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    int daysUntil = (targetWeekday - scheduled.weekday) % 7;
    if (daysUntil < 0) daysUntil += 7;
    scheduled = scheduled.add(Duration(days: daysUntil));

    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 7));
    }
    return scheduled;
  }
}
