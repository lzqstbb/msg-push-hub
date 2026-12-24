import Flutter
import UIKit
import UserNotifications

public final class FlashinfoPushPlugin: NSObject, FlutterPlugin {
  private static let shared = FlashinfoPushPlugin()
  public static func register(with registrar: FlutterPluginRegistrar) {
    shared.setup(registrar)
  }
  public static func received(_ id: String) {
    shared.pushChannel?.invokeMethod("received", arguments: id)
  }
  public static func opened(_ id: String) {
    shared.pushPrefs.set(id, forKey: "pushNotice")
    shared.pushChannel?.invokeMethod("changed", arguments: nil)
  }
  public static func registered(_ data: Data) { shared.saveToken(data) }
  private var pushChannel: FlutterMethodChannel?
  private let pushPrefs = UserDefaults.standard
  private func pushValue(_ key: String) -> String {
    if let value = pushPrefs.string(forKey: key) { return value }
    let value = UUID().uuidString.lowercased()
    pushPrefs.set(value, forKey: key)
    return value
  }

  private func setup(_ registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "flashinfo/remote_push", binaryMessenger: registrar.messenger())
    pushChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "settings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        result(nil)
      case "state":
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { allowed, _ in
          DispatchQueue.main.async {
            if allowed { UIApplication.shared.registerForRemoteNotifications() }
            result(["installation": self.pushValue("pushInstallation"), "secret": self.pushValue("pushSecret"),
                    "generation": self.pushPrefs.string(forKey: "pushGeneration") ?? "0",
                    "notice": self.pushPrefs.string(forKey: "pushNotice") ?? "", "vendor": "apns",
                    "token": self.pushPrefs.string(forKey: "pushToken") ?? "", "allowed": allowed] as [String: Any])
          }
        }
      case "save":
        let data = call.arguments as? [String: String]
        if let value = data?["generation"] { self.pushPrefs.set(value, forKey: "pushGeneration") }
        if let id = data?["notice"], self.pushPrefs.string(forKey: "pushNotice") == id {
          self.pushPrefs.removeObject(forKey: "pushNotice")
        }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func saveToken(_ deviceToken: Data) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    if token != pushPrefs.string(forKey: "pushToken") {
      pushPrefs.set(token, forKey: "pushToken")
      pushChannel?.invokeMethod("changed", arguments: nil)
    }
  }
}
