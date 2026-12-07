import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let cbtSecurityChannelName = "com.sekolah.siak/cbt_security"
  private var cbtSecurityChannel: FlutterMethodChannel?
  private var isExamModeActive = false
  private var privacyOverlayView: UIView?
  private var captureOverlayView: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CbtSecurityPlugin") {
      let channel = FlutterMethodChannel(
        name: cbtSecurityChannelName,
        binaryMessenger: registrar.messenger()
      )
      cbtSecurityChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleCbtSecurityCall(call, result: result)
      }
    }
  }

  private func handleCbtSecurityCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "enableSecureExamMode":
        self.enableSecureExamMode()
        result(true)
      case "disableSecureExamMode":
        self.disableSecureExamMode()
        result(true)
      case "requestScreenPinning":
        // iOS mengandalkan Guided Access bawaan sistem (tanpa entitlement MDM/Assessment khusus Apple)
        result(UIAccessibility.isGuidedAccessEnabled)
      case "isLockTaskActive":
        result(UIAccessibility.isGuidedAccessEnabled)
      case "isInMultiWindowMode":
        result(self.isRunningInSplitView())
      case "isScreenCaptured":
        result(UIScreen.main.isCaptured)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func enableSecureExamMode() {
    isExamModeActive = true
    UIApplication.shared.isIdleTimerDisabled = true
    registerSecurityObservers()

    if UIScreen.main.isCaptured {
      showCaptureOverlay()
      cbtSecurityChannel?.invokeMethod("onScreenCaptured", arguments: ["isCaptured": true])
    } else {
      hideCaptureOverlay()
    }
  }

  private func disableSecureExamMode() {
    isExamModeActive = false
    UIApplication.shared.isIdleTimerDisabled = false
    unregisterSecurityObservers()
    hidePrivacyOverlay()
    hideCaptureOverlay()
  }

  private func registerSecurityObservers() {
    unregisterSecurityObservers()
    let nc = NotificationCenter.default
    nc.addObserver(
      self,
      selector: #selector(handleScreenshotTaken),
      name: UIApplication.userDidTakeScreenshotNotification,
      object: nil
    )
    nc.addObserver(
      self,
      selector: #selector(handleScreenCaptureChanged),
      name: UIScreen.capturedDidChangeNotification,
      object: nil
    )
    nc.addObserver(
      self,
      selector: #selector(handleWillResignActive),
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
    nc.addObserver(
      self,
      selector: #selector(handleDidBecomeActive),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  private func unregisterSecurityObservers() {
    let nc = NotificationCenter.default
    nc.removeObserver(self, name: UIApplication.userDidTakeScreenshotNotification, object: nil)
    nc.removeObserver(self, name: UIScreen.capturedDidChangeNotification, object: nil)
    nc.removeObserver(self, name: UIApplication.willResignActiveNotification, object: nil)
    nc.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  @objc private func handleScreenshotTaken() {
    guard isExamModeActive else { return }
    cbtSecurityChannel?.invokeMethod("onScreenshotDetected", arguments: nil)
  }

  @objc private func handleScreenCaptureChanged() {
    guard isExamModeActive else { return }
    let captured = UIScreen.main.isCaptured
    if captured {
      showCaptureOverlay()
    } else {
      hideCaptureOverlay()
    }
    cbtSecurityChannel?.invokeMethod("onScreenCaptured", arguments: ["isCaptured": captured])
  }

  @objc private func handleWillResignActive() {
    guard isExamModeActive else { return }
    showPrivacyOverlay()
    cbtSecurityChannel?.invokeMethod("onFocusLost", arguments: nil)
  }

  @objc private func handleDidBecomeActive() {
    guard isExamModeActive else { return }
    hidePrivacyOverlay()
    if UIScreen.main.isCaptured {
      showCaptureOverlay()
      cbtSecurityChannel?.invokeMethod("onScreenCaptured", arguments: ["isCaptured": true])
    } else {
      hideCaptureOverlay()
    }
    cbtSecurityChannel?.invokeMethod("onFocusGained", arguments: nil)
  }

  private func activeKeyWindow() -> UIWindow? {
    if #available(iOS 13.0, *) {
      return UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }
        ?? UIApplication.shared.connectedScenes
          .compactMap { $0 as? UIWindowScene }
          .first?.windows.first
    }
    return UIApplication.shared.keyWindow
  }

  private func isRunningInSplitView() -> Bool {
    guard let win = activeKeyWindow() else { return false }
    let screenBounds = UIScreen.main.bounds
    return win.bounds.width < (screenBounds.width * 0.9)
  }

  private func buildBlackoutView(title: String, subtitle: String, in window: UIWindow) -> UIView {
    let overlay = UIView(frame: window.bounds)
    overlay.backgroundColor = UIColor(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0, alpha: 1.0)
    overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]

    let stack = UIStackView()
    stack.axis = .vertical
    stack.alignment = .center
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false

    let titleLabel = UILabel()
    titleLabel.text = title
    titleLabel.textColor = .white
    titleLabel.font = UIFont.boldSystemFont(ofSize: 18)
    titleLabel.textAlignment = .center
    titleLabel.numberOfLines = 0

    let subLabel = UILabel()
    subLabel.text = subtitle
    subLabel.textColor = UIColor(white: 0.82, alpha: 1.0)
    subLabel.font = UIFont.systemFont(ofSize: 13)
    subLabel.textAlignment = .center
    subLabel.numberOfLines = 0

    stack.addArrangedSubview(titleLabel)
    stack.addArrangedSubview(subLabel)
    overlay.addSubview(stack)

    NSLayoutConstraint.activate([
      stack.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
      stack.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 28),
      stack.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -28),
    ])

    return overlay
  }

  private func showPrivacyOverlay() {
    guard privacyOverlayView == nil, let window = activeKeyWindow() else { return }
    let view = buildBlackoutView(
      title: "Layar Ujian Dilindungi",
      subtitle: "Kembali ke aplikasi ujian untuk melanjutkan pengerjaan soal.",
      in: window
    )
    window.addSubview(view)
    privacyOverlayView = view
  }

  private func hidePrivacyOverlay() {
    privacyOverlayView?.removeFromSuperview()
    privacyOverlayView = nil
  }

  private func showCaptureOverlay() {
    guard captureOverlayView == nil, let window = activeKeyWindow() else { return }
    let view = buildBlackoutView(
      title: "Rekam Layar Terdeteksi",
      subtitle: "Matikan perekaman layar / Screen Mirroring untuk melanjutkan ujian CBT. Kejadian ini telah dilaporkan ke pengawas.",
      in: window
    )
    window.addSubview(view)
    captureOverlayView = view
  }

  private func hideCaptureOverlay() {
    captureOverlayView?.removeFromSuperview()
    captureOverlayView = nil
  }

  deinit {
    unregisterSecurityObservers()
  }
}
