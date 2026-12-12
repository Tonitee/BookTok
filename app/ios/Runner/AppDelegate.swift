import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lembretes de leitura (flutter_local_notifications).
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Ícones do app (AppIcon = padrão da loja; AppIcon-B/C/D = alternativos no Assets.xcassets).
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LidoAppIcon") else { return }
    let channel = FlutterMethodChannel(name: "lido/app_icon", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "get":
        let name = UIApplication.shared.alternateIconName
        result(name.map { String($0.suffix(1)).lowercased() } ?? "a")
      case "set":
        guard let key = call.arguments as? String, ["a", "b", "c", "d"].contains(key) else {
          result(FlutterError(code: "bad_icon", message: "Ícone desconhecido", details: nil))
          return
        }
        guard UIApplication.shared.supportsAlternateIcons else { result(nil); return }
        let name: String? = key == "a" ? nil : "AppIcon-\(key.uppercased())"
        UIApplication.shared.setAlternateIconName(name) { error in
          if let error = error {
            result(FlutterError(code: "set_failed", message: error.localizedDescription, details: nil))
          } else {
            result(nil)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
