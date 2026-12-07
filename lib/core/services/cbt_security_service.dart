import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Layanan Keamanan Native Android & iOS untuk Modul Ujian CBT:
/// - Android: FLAG_SECURE (blokir screenshot, rekam layar, thumbnail Recent Apps),
///   Immersive Sticky Fullscreen, Screen Pinning (Lock Task), deteksi fokus & split-screen.
/// - iOS: Deteksi Screenshot (userDidTakeScreenshotNotification) & Rekam Layar/Mirroring (UIScreen.isCaptured),
///   tabir hitam App Switcher (willResignActive), Keep Screen On (isIdleTimerDisabled),
///   UIRequiresFullScreen (blokir Split View iPad), dan pengecekan Guided Access.
class CbtSecurityService {
  static const MethodChannel _channel = MethodChannel('com.sekolah.siak/cbt_security');

  static VoidCallback? _onFocusLost;
  static VoidCallback? _onFocusGained;
  static void Function(bool isMultiWindow)? _onMultiWindowChanged;
  static VoidCallback? _onScreenshotDetected;
  static void Function(bool isCaptured)? _onScreenCapturedChanged;
  static bool _handlerRegistered = false;

  static void registerListeners({
    VoidCallback? onFocusLost,
    VoidCallback? onFocusGained,
    void Function(bool isMultiWindow)? onMultiWindowChanged,
    VoidCallback? onScreenshotDetected,
    void Function(bool isCaptured)? onScreenCapturedChanged,
  }) {
    _onFocusLost = onFocusLost;
    _onFocusGained = onFocusGained;
    _onMultiWindowChanged = onMultiWindowChanged;
    _onScreenshotDetected = onScreenshotDetected;
    _onScreenCapturedChanged = onScreenCapturedChanged;
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onFocusLost':
          _onFocusLost?.call();
          break;
        case 'onFocusGained':
          _onFocusGained?.call();
          break;
        case 'onMultiWindowChanged':
          final args = call.arguments;
          if (args is Map) {
            _onMultiWindowChanged?.call(args['isInMultiWindowMode'] == true);
          }
          break;
        case 'onScreenshotDetected':
          _onScreenshotDetected?.call();
          break;
        case 'onScreenCaptured':
          final args = call.arguments;
          if (args is Map) {
            _onScreenCapturedChanged?.call(args['isCaptured'] == true);
          }
          break;
      }
    });
  }

  static void clearListeners() {
    _onFocusLost = null;
    _onFocusGained = null;
    _onMultiWindowChanged = null;
    _onScreenshotDetected = null;
    _onScreenCapturedChanged = null;
  }

  static Future<void> enableExamMode({
    required bool fullscreen,
    bool pinScreen = false,
  }) async {
    if (fullscreen) {
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } catch (_) {}
    }
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('enableSecureExamMode', {
        'pinScreen': pinScreen,
      });
    } on MissingPluginException {
      // Tetap aman berjalan pada Hot Restart sebelum rebuild native
    } catch (_) {}
  }

  static Future<void> disableExamMode() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {}
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('disableSecureExamMode');
    } on MissingPluginException {
      // Ignore bila native channel belum terkompilasi
    } catch (_) {}
  }

  static Future<bool> requestScreenPinning() async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('requestScreenPinning');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isInMultiWindowMode() async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isInMultiWindowMode');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isLockTaskActive() async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isLockTaskActive');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isScreenCaptured() async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isScreenCaptured');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static String? _cachedDeviceInfo;

  /// Membaca merk, tipe perangkat, jenis (HP/Tablet), dan versi OS dari Android native
  /// (mis. "Samsung SM-A546E (Android 14)" atau "Samsung SM-X210 • Tablet (Android 14)").
  static Future<String> getDetailedDeviceInfo() async {
    if (_cachedDeviceInfo != null && _cachedDeviceInfo!.isNotEmpty) {
      return _cachedDeviceInfo!;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final raw = await _channel.invokeMethod<dynamic>('getDeviceInfo');
        if (raw is Map) {
          final mfg = (raw['manufacturer']?.toString() ?? '').trim();
          final brand = (raw['brand']?.toString() ?? '').trim();
          final model = (raw['model']?.toString() ?? '').trim();
          final ver = (raw['androidVersion']?.toString() ?? '').trim();
          final isTablet = raw['isTablet'] == true;

          String vendor = mfg.isNotEmpty ? mfg : brand;
          if (vendor.isNotEmpty) {
            vendor = vendor[0].toUpperCase() + vendor.substring(1);
          }

          String namePart;
          if (vendor.isNotEmpty && model.isNotEmpty) {
            namePart = model.toLowerCase().startsWith(vendor.toLowerCase())
                ? model
                : '$vendor $model';
          } else {
            namePart = model.isNotEmpty ? model : (vendor.isNotEmpty ? vendor : 'Android');
          }

          final formFactor = isTablet ? ' • Tablet' : '';
          final osPart = ver.isNotEmpty ? ' (Android $ver)' : ' (Android)';
          _cachedDeviceInfo = '$namePart$formFactor$osPart';
          return _cachedDeviceInfo!;
        }
      } catch (_) {}
    }

    if (kIsWeb) return 'Browser Web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Smartphone (Android)';
      case TargetPlatform.iOS:
        return 'iPhone / iPad (iOS)';
      case TargetPlatform.windows:
        return 'PC (Windows)';
      case TargetPlatform.macOS:
        return 'Mac (macOS)';
      default:
        return 'Perangkat Mobile';
    }
  }
}
