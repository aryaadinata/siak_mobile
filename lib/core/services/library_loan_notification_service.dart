import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'teacher_schedule_notification_service.dart';

class LibraryReminderState {
  final bool enabled;
  final bool remindH1; // H-1 pukul 08:00
  final bool remindDueDay; // Hari-H pukul 07:30
  final int scheduledCount;
  final int trackedLoanCount;
  final bool permissionGranted;
  final bool exactAlarmGranted;
  final String? lastSyncedAt;

  const LibraryReminderState({
    this.enabled = true,
    this.remindH1 = true,
    this.remindDueDay = true,
    this.scheduledCount = 0,
    this.trackedLoanCount = 0,
    this.permissionGranted = true,
    this.exactAlarmGranted = false,
    this.lastSyncedAt,
  });
}

/// Layanan Notifikasi Lokal Pengingat Jatuh Tempo Buku Perpustakaan (Pustaloka).
/// - Berlaku untuk Siswa & Guru (0% beban server SIAK saat notifikasi berbunyi).
/// - Menjadwalkan pengingat H-1 (08:00), Hari-H (07:30), serta pengingat buku terlambat.
/// - Rentang ID notifikasi terisolasi: 22000–22999.
class LibraryLoanNotificationService {
  static const String _channelId = 'library_due_reminder_v1';
  static const String _channelName = 'Jatuh Tempo Perpustakaan';
  static const String _channelDesc =
      'Pengingat otomatis H-1 dan Hari-H sebelum tenggat pengembalian buku perpustakaan.';

  static const String _prefEnabledKey = 'library_due_notif_enabled';
  static const String _prefH1Key = 'library_due_notif_h1';
  static const String _prefDueDayKey = 'library_due_notif_due_day';
  static const String _prefScheduledIdsKey = 'library_due_notif_ids';
  static const String _prefScheduledCountKey = 'library_due_notif_count';
  static const String _prefTrackedLoansKey = 'library_due_notif_tracked_loans';
  static const String _prefLastSyncKey = 'library_due_notif_last_sync';
  static const String _prefCachedLoansKey = 'library_due_notif_cached_loans';

  static const int _baseNotifId = 22000;
  static const int _testNotifId = 22999;

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  static bool get _isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  static Future<LibraryReminderState> loadState() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefEnabledKey) ?? true;
    final remindH1 = prefs.getBool(_prefH1Key) ?? true;
    final remindDueDay = prefs.getBool(_prefDueDayKey) ?? true;
    final count = prefs.getInt(_prefScheduledCountKey) ?? 0;
    final tracked = prefs.getInt(_prefTrackedLoansKey) ?? 0;
    final lastSync = prefs.getString(_prefLastSyncKey);

    bool permGranted = true;
    bool exactGranted = false;

    if (_isSupportedPlatform) {
      await TeacherScheduleNotificationService.initialize();
      try {
        if (defaultTargetPlatform == TargetPlatform.android) {
          final androidImpl = _plugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
          permGranted = (await androidImpl?.areNotificationsEnabled()) ?? true;
          exactGranted = (await androidImpl?.canScheduleExactNotifications()) ?? false;
        }
      } catch (_) {}
    }

    return LibraryReminderState(
      enabled: enabled,
      remindH1: remindH1,
      remindDueDay: remindDueDay,
      scheduledCount: count,
      trackedLoanCount: tracked,
      permissionGranted: permGranted,
      exactAlarmGranted: exactGranted,
      lastSyncedAt: lastSync,
    );
  }

  static Future<void> savePreferences({
    bool? enabled,
    bool? remindH1,
    bool? remindDueDay,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (enabled != null) await prefs.setBool(_prefEnabledKey, enabled);
    if (remindH1 != null) await prefs.setBool(_prefH1Key, remindH1);
    if (remindDueDay != null) await prefs.setBool(_prefDueDayKey, remindDueDay);
  }

  static Future<void> cancelAllLibraryReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final storedIds = prefs.getStringList(_prefScheduledIdsKey) ?? const [];

    if (_isSupportedPlatform) {
      await TeacherScheduleNotificationService.initialize();
      for (final raw in storedIds) {
        final id = int.tryParse(raw);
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

    await prefs.setStringList(_prefScheduledIdsKey, const []);
    await prefs.setInt(_prefScheduledCountKey, 0);
  }

  /// Sinkronisasi ulang menggunakan daftar pinjaman terakhir yang sudah tersimpan di perangkat
  /// (dipakai saat pengguna mengubah preferensi toggle H-1 / Hari-H tanpa memanggil server lagi).
  static Future<LibraryReminderState> resyncFromCache({
    bool requestPermissionIfNeeded = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefCachedLoansKey);
    List<Map<String, dynamic>> loans = [];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          loans = decoded.whereType<Map<String, dynamic>>().toList();
        }
      } catch (_) {}
    }
    return syncWithLoans(loans, requestPermissionIfNeeded: requestPermissionIfNeeded);
  }

  /// Jadwalkan notifikasi jatuh tempo dari daftar pinjaman aktif (0 request HTTP tambahan).
  static Future<LibraryReminderState> syncWithLoans(
    List<Map<String, dynamic>> activeLoans, {
    bool requestPermissionIfNeeded = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    // Simpan salinan ringkas ke cache lokal agar bisa re-sync saat preferensi diubah
    try {
      final compact = activeLoans.map((l) => {
        'id': l['id'],
        'loan_code': l['loan_code'],
        'book_title': l['book_title'] ?? l['title'],
        'due_date': l['due_date'],
        'return_date': l['return_date'],
        'status': l['status'],
      }).toList();
      await prefs.setString(_prefCachedLoansKey, jsonEncode(compact));
    } catch (_) {}

    final enabled = prefs.getBool(_prefEnabledKey) ?? true;
    final remindH1 = prefs.getBool(_prefH1Key) ?? true;
    final remindDueDay = prefs.getBool(_prefDueDayKey) ?? true;

    if (!enabled) {
      await cancelAllLibraryReminders();
      await prefs.setInt(_prefTrackedLoansKey, activeLoans.length);
      return loadState();
    }

    if (!_isSupportedPlatform) {
      await prefs.setInt(_prefTrackedLoansKey, activeLoans.length);
      return loadState();
    }

    await TeacherScheduleNotificationService.initialize();

    if (requestPermissionIfNeeded) {
      final granted = await TeacherScheduleNotificationService.requestPermission();
      if (!granted) {
        return loadState();
      }
    }

    await cancelAllLibraryReminders();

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

    final now = tz.TZDateTime.now(tz.local);
    final todayStart = tz.TZDateTime(tz.local, now.year, now.month, now.day);

    final scheduledIds = <String>[];
    int scheduledCount = 0;
    int trackedWithDue = 0;
    int nextId = _baseNotifId;

    for (final loan in activeLoans) {
      if (nextId >= _testNotifId - 5) break;

      final status = (loan['status']?.toString() ?? '').trim().toLowerCase();
      final returnDate = loan['return_date']?.toString().trim() ?? '';
      if (status == 'dikembalikan' || status == 'returned' || (returnDate.isNotEmpty && returnDate != 'null')) {
        continue;
      }

      final dueRaw = (loan['due_date']?.toString() ?? '').trim();
      final dueDt = _parseDateOnly(dueRaw);
      if (dueDt == null) continue;

      trackedWithDue++;
      final titleText = (loan['book_title'] ?? loan['title'] ?? 'Buku Perpustakaan').toString().trim();
      final loanCode = (loan['loan_code']?.toString() ?? '').trim();
      final dueLabel = _formatDateIndo(dueDt);
      final dueDayStart = tz.TZDateTime(tz.local, dueDt.year, dueDt.month, dueDt.day);

      // 1. Pengingat H-1 pukul 08:00
      if (remindH1) {
        final h1Time = dueDayStart.subtract(const Duration(days: 1)).add(const Duration(hours: 8));
        if (h1Time.isAfter(now)) {
          final ok = await _scheduleOne(
            id: nextId,
            title: 'Jatuh Tempo Buku Besok • $titleText',
            body:
                'Buku "$titleText" jatuh tempo besok ($dueLabel). Kembalikan atau perpanjang agar terhindar dari denda.',
            scheduledDate: h1Time,
            scheduleMode: scheduleMode,
            payload: 'library_due_h1:$loanCode',
          );
          if (ok) {
            scheduledIds.add('$nextId');
            scheduledCount++;
            nextId++;
          }
        }
      }

      // 2. Pengingat Hari-H pukul 07:30
      if (remindDueDay) {
        final dueMorning = dueDayStart.add(const Duration(hours: 7, minutes: 30));
        if (dueMorning.isAfter(now)) {
          final ok = await _scheduleOne(
            id: nextId,
            title: 'Jatuh Tempo Buku Hari Ini • $titleText',
            body:
                'Hari ini ($dueLabel) batas pengembalian buku "$titleText"${loanCode.isNotEmpty ? ' ($loanCode)' : ''}. Segera kembalikan ke perpustakaan.',
            scheduledDate: dueMorning,
            scheduleMode: scheduleMode,
            payload: 'library_due_today:$loanCode',
          );
          if (ok) {
            scheduledIds.add('$nextId');
            scheduledCount++;
            nextId++;
          }
        }
      }

      // 3. Jika sudah melewati jatuh tempo (terlambat), jadwalkan 1 pengingat pagi berikutnya (07:30)
      if (dueDayStart.isBefore(todayStart) || status == 'terlambat') {
        tz.TZDateTime reminderTime = todayStart.add(const Duration(days: 1, hours: 7, minutes: 30));
        final todayMorning = todayStart.add(const Duration(hours: 7, minutes: 30));
        if (todayMorning.isAfter(now)) {
          reminderTime = todayMorning;
        }
        final ok = await _scheduleOne(
          id: nextId,
          title: 'Buku Perpustakaan Terlambat • $titleText',
          body:
              'Buku "$titleText" telah melewati jatuh tempo ($dueLabel). Mohon segera dikembalikan ke perpustakaan.',
          scheduledDate: reminderTime,
          scheduleMode: scheduleMode,
          payload: 'library_overdue:$loanCode',
        );
        if (ok) {
          scheduledIds.add('$nextId');
          scheduledCount++;
          nextId++;
        }
      }
    }

    await prefs.setStringList(_prefScheduledIdsKey, scheduledIds);
    await prefs.setInt(_prefScheduledCountKey, scheduledCount);
    await prefs.setInt(_prefTrackedLoansKey, trackedWithDue);
    await prefs.setString(_prefLastSyncKey, DateTime.now().toIso8601String());

    return loadState();
  }

  static Future<bool> sendTestNotification({
    String? sampleBookTitle,
    String? sampleDueDate,
  }) async {
    if (!_isSupportedPlatform) return false;
    await TeacherScheduleNotificationService.initialize();
    final granted = await TeacherScheduleNotificationService.requestPermission();
    if (!granted) return false;

    final book = (sampleBookTitle?.trim().isNotEmpty == true)
        ? sampleBookTitle!.trim()
        : 'Buku Referensi Perpustakaan';
    final due = (sampleDueDate?.trim().isNotEmpty == true)
        ? sampleDueDate!.trim()
        : 'Besok';
    final body =
        'Buku "$book" jatuh tempo ($due). Ini adalah notifikasi uji coba pengingat jatuh tempo perpustakaan.';

    try {
      await _plugin.show(
        id: _testNotifId,
        title: 'Pengingat Jatuh Tempo Buku • $book',
        body: body,
        notificationDetails: _buildDetails(body: body),
        payload: 'library_due_test',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _scheduleOne({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidScheduleMode scheduleMode,
    required String payload,
  }) async {
    final details = _buildDetails(body: body);
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: scheduleMode,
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

  static NotificationDetails _buildDetails({required String body}) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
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

  static DateTime? _parseDateOnly(String raw) {
    if (raw.isEmpty || raw == '-' || raw.toLowerCase() == 'null') return null;
    final clean = raw.length >= 10 ? raw.substring(0, 10) : raw;
    return DateTime.tryParse(clean);
  }

  static String _formatDateIndo(DateTime dt) {
    const months = [
      '', 'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final m = (dt.month >= 1 && dt.month <= 12) ? months[dt.month] : '${dt.month}';
    return '${dt.day} $m ${dt.year}';
  }
}
