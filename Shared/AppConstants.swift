import Foundation

enum AppConstants {
    static let appGroupID = "group.com.trollclip.app"
    static let bundleID = "com.trollclip.app"
    static let keyboardBundleID = "com.trollclip.app.keyboard"
    static let urlScheme = "trollclip"
    static let latestReleaseAPIURL = "https://api.github.com/repos/Leozkennedy/TrollClip-/releases/latest"

    /// System-wide Darwin notification posted by iOS when the pasteboard changes.
    static let darwinClipboardChangedNotification = "com.apple.pasteboard.notify.changed"

    /// Internal Darwin notification used to synchronize changes between the main app and the keyboard extension.
    static let darwinStoreUpdatedNotification = "com.trollclip.app.storeUpdated"

    enum DefaultsKey {
        static let maxUnpinnedItems = "trollclip.maxUnpinnedItems"
        static let autoCaptureOnKeyboard = "trollclip.autoCaptureOnKeyboard"
        static let backgroundMonitorEnabled = "trollclip.backgroundMonitorEnabled"
        static let notifyOnBackgroundCapture = "trollclip.notifyOnBackgroundCapture"
        static let lastCapturedChangeCount = "trollclip.lastCapturedChangeCount"
        static let pendingBackgroundChange = "trollclip.pendingBackgroundChange"
    }
}
