import ActivityKit
import AppIntents
import Flutter
import UIKit
import UserNotifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // يُظهر تنبيهات مُتَّسَع حتى والتطبيق مفتوح (flutter_local_notifications).
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    // تجديد التنبيهات بالخلفية (Background App Refresh): كل 6 ساعات تقريبًا.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "app.muttasa.refresh",
      earliestBeginInSeconds: NSNumber(value: 6 * 60 * 60)
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // إشعارات المجموعات (APNs): الرمز يروح لفلاتر ويتحفظ في السيرفر.
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let t = deviceToken.map { String(format: "%02x", $0) }.joined()
    PushBridge.token = t
    PushBridge.channel?.invokeMethod("token", arguments: t)
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // إشعار مجموعة والتطبيق مفتوح: يظهر مثل الواتساب.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if notification.request.content.userInfo["group"] != nil {
      completionHandler([.banner, .list, .sound])
      return
    }
    super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
  }

  // ضغطة إشعار مجموعة: تفتح البطاقة نفسها.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    if let g = info["group"] as? String {
      var p: [String: String] = ["group": g]
      if let i = info["item"] as? String { p["item"] = i }
      if PushBridge.ready, let ch = PushBridge.channel {
        ch.invokeMethod("tap", arguments: p)
      } else {
        PushBridge.pending = p
      }
      completionHandler()
      return
    }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let reg = engineBridge.pluginRegistry.registrar(forPlugin: "MuttasaShortcuts") {
      let ch = FlutterMethodChannel(name: "muttasa/shortcuts", binaryMessenger: reg.messenger())
      ch.setMethodCallHandler { call, result in
        // «take»: يرجّع الاختصار المعلّق (من Siri قبل ما يجهز فلاتر) ويمسحه.
        if call.method == "take" {
          let d = UserDefaults.standard
          let v = d.string(forKey: ShortcutBridge.key)
          d.removeObject(forKey: ShortcutBridge.key)
          result(v)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      ShortcutBridge.channel = ch
    }
    if let reg = engineBridge.pluginRegistry.registrar(forPlugin: "MuttasaPush") {
      let ch = FlutterMethodChannel(name: "muttasa/push", binaryMessenger: reg.messenger())
      ch.setMethodCallHandler { call, result in
        switch call.method {
        case "register":
          PushBridge.ready = true
          UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            DispatchQueue.main.async {
              if ok { UIApplication.shared.registerForRemoteNotifications() }
              if let t = PushBridge.token { PushBridge.channel?.invokeMethod("token", arguments: t) }
            }
          }
          result(nil)
        case "launch":
          // ضغطة إشعار فتحت التطبيق قبل ما يجهز فلاتر.
          PushBridge.ready = true
          let p = PushBridge.pending
          PushBridge.pending = nil
          result(p)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
      PushBridge.channel = ch
    }
    if let reg = engineBridge.pluginRegistry.registrar(forPlugin: "MuttasaLive") {
      let ch = FlutterMethodChannel(name: "muttasa/live", binaryMessenger: reg.messenger())
      ch.setMethodCallHandler { call, result in
        if #available(iOS 16.1, *) {
          LiveBridge.handle(call, result)
        } else {
          result(nil)
        }
      }
    }
  }
}

enum PushBridge {
  static var channel: FlutterMethodChannel?
  static var token: String?
  static var pending: [String: String]?
  static var ready = false
}

// ---------------------------------------------------------------------------
// Live Activity: عدّاد واحد بالكثير (النوم/القيلولة أو المؤقّت).
// ---------------------------------------------------------------------------

@available(iOS 16.1, *)
enum LiveBridge {
  static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "show":
      guard let a = call.arguments as? [String: Any],
        let kind = a["kind"] as? String,
        let title = a["title"] as? String,
        let startMs = a["start"] as? NSNumber
      else {
        result(nil)
        return
      }
      let endMs = a["end"] as? NSNumber
      let state = MuttasaActivityAttributes.ContentState(
        title: title,
        subtitle: a["subtitle"] as? String ?? "",
        symbol: a["symbol"] as? String ?? "timer",
        start: Date(timeIntervalSince1970: startMs.doubleValue / 1000),
        end: endMs.map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
      )
      Task {
        await show(kind: kind, state: state)
        result(nil)
      }
    case "end":
      Task {
        await endAll()
        result(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  static func show(kind: String, state: MuttasaActivityAttributes.ContentState) async {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let current = Activity<MuttasaActivityAttributes>.activities
    if let same = current.first(where: { $0.attributes.kind == kind }) {
      await same.update(using: state)
      for other in current where other.id != same.id {
        await other.end(dismissalPolicy: .immediate)
      }
      return
    }
    for other in current {
      await other.end(dismissalPolicy: .immediate)
    }
    _ = try? Activity.request(
      attributes: MuttasaActivityAttributes(kind: kind),
      contentState: state,
      pushType: nil
    )
  }

  static func endAll() async {
    for a in Activity<MuttasaActivityAttributes>.activities {
      await a.end(dismissalPolicy: .immediate)
    }
  }
}

// ---------------------------------------------------------------------------
// Siri واختصارات iOS: «صار شي في متّسع»، «أضف في متّسع»، «بنام الحين في متّسع».
// كل واحد يفتح التطبيق على ورقته، بنفس طريق اختصارات الأيقونة.
// ---------------------------------------------------------------------------

enum ShortcutBridge {
  static let key = "muttasa.shortcut"
  static var channel: FlutterMethodChannel?

  static func open(_ type: String) {
    UserDefaults.standard.set(type, forKey: key)
    DispatchQueue.main.async {
      guard let ch = channel else { return }
      UserDefaults.standard.removeObject(forKey: key)
      ch.invokeMethod("open", arguments: type)
    }
  }
}

@available(iOS 16.0, *)
struct SuddenIntent: AppIntent {
  static var title: LocalizedStringResource = "صار شي"
  static var description = IntentDescription("سجّل شي صار الحين: دواء، أكل، ضيوف…")
  static var openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult {
    ShortcutBridge.open("sudden")
    return .result()
  }
}

@available(iOS 16.0, *)
struct AddIntent: AppIntent {
  static var title: LocalizedStringResource = "أضف لجدولي"
  static var description = IntentDescription("أضف مهمة أو موعد أو عادة")
  static var openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult {
    ShortcutBridge.open("add")
    return .result()
  }
}

@available(iOS 16.0, *)
struct SleepIntent: AppIntent {
  static var title: LocalizedStringResource = "بنام الحين"
  static var description = IntentDescription("ادخل وضع النوم")
  static var openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult {
    ShortcutBridge.open("sleep")
    return .result()
  }
}

@available(iOS 16.0, *)
struct MuttasaShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: SuddenIntent(),
      phrases: [
        "صار شي في \(.applicationName)",
        "سجّل في \(.applicationName)",
      ]
    )
    AppShortcut(
      intent: AddIntent(),
      phrases: [
        "أضف في \(.applicationName)",
        "أضف لجدولي في \(.applicationName)",
      ]
    )
    AppShortcut(
      intent: SleepIntent(),
      phrases: [
        "بنام الحين في \(.applicationName)",
        "وضع النوم في \(.applicationName)",
      ]
    )
  }
}
