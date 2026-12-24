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
