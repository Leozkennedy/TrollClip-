import SwiftUI
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            BackgroundClipboardMonitor.shared.captureOnForeground(source: "Notificación", force: true)
        }
        completionHandler()
    }
}

@main
struct TrollClipApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ClipboardStore.shared
    @StateObject private var monitor = BackgroundClipboardMonitor.shared
    @StateObject private var updater = UpdateChecker.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(monitor)
                .environmentObject(updater)
                .onOpenURL { url in
                    if url.scheme?.lowercased() == AppConstants.urlScheme {
                        monitor.captureOnForeground(source: "Atajo", force: true)
                    }
                }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                store.reloadFromDisk()
                monitor.captureOnForeground(source: "App")
                updater.checkForUpdatesIfNeeded()
            }
        }
    }
}
