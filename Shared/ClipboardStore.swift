import Combine
import Foundation
import UIKit

enum ClipFilter: String, CaseIterable, Identifiable {
    case all = "Todo"
    case pinned = "Fijados"
    case links = "Enlaces"

    var id: String { rawValue }
}

enum CaptureOutcome: Equatable {
    case captured(ClipboardItem)
    case bumped(ClipboardItem)
    case unchanged
    case emptyOrDenied
}

final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()

    @Published private(set) var items: [ClipboardItem] = []
    @Published private(set) var isAppGroupAvailable: Bool = false

    @Published var maxUnpinnedItems: Int {
        didSet {
            defaults.set(maxUnpinnedItems, forKey: AppConstants.DefaultsKey.maxUnpinnedItems)
            trimUnpinnedIfNeededAndPersist()
        }
    }

    @Published var autoCaptureOnKeyboard: Bool {
        didSet {
            defaults.set(autoCaptureOnKeyboard, forKey: AppConstants.DefaultsKey.autoCaptureOnKeyboard)
        }
    }

    @Published var backgroundMonitorEnabled: Bool {
        didSet {
            defaults.set(backgroundMonitorEnabled, forKey: AppConstants.DefaultsKey.backgroundMonitorEnabled)
        }
    }

    @Published var notifyOnBackgroundCapture: Bool {
        didSet {
            defaults.set(notifyOnBackgroundCapture, forKey: AppConstants.DefaultsKey.notifyOnBackgroundCapture)
        }
    }

    private let defaults: UserDefaults
    private let storageURL: URL
    private let fileCoordinator = NSFileCoordinator()
    private let ioQueue = DispatchQueue(label: "com.trollclip.app.storeQueue", qos: .userInitiated)
    private var isObservingDarwinChanges = false

    var lastCapturedChangeCount: Int {
        get {
            defaults.object(forKey: AppConstants.DefaultsKey.lastCapturedChangeCount) as? Int ?? -1
        }
        set {
            defaults.set(newValue, forKey: AppConstants.DefaultsKey.lastCapturedChangeCount)
        }
    }

    var hasPendingBackgroundChange: Bool {
        get { defaults.bool(forKey: AppConstants.DefaultsKey.pendingBackgroundChange) }
        set { defaults.set(newValue, forKey: AppConstants.DefaultsKey.pendingBackgroundChange) }
    }

    var storageLocationDescription: String {
        storageURL.path
    }

    private init() {
        let fileManager = FileManager.default
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroupID),
           let groupDefaults = UserDefaults(suiteName: AppConstants.appGroupID) {
            self.isAppGroupAvailable = true
            self.defaults = groupDefaults
            let dir = groupURL.appendingPathComponent("TrollClipData", isDirectory: true)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("history.json")
        } else {
            self.isAppGroupAvailable = false
            self.defaults = .standard
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            let dir = appSupport.appendingPathComponent("TrollClipData", isDirectory: true)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("history.json")
        }

        let storedMax = defaults.integer(forKey: AppConstants.DefaultsKey.maxUnpinnedItems)
        self.maxUnpinnedItems = storedMax > 0 ? storedMax : 150

        if defaults.object(forKey: AppConstants.DefaultsKey.autoCaptureOnKeyboard) == nil {
            defaults.set(true, forKey: AppConstants.DefaultsKey.autoCaptureOnKeyboard)
        }
        self.autoCaptureOnKeyboard = defaults.bool(forKey: AppConstants.DefaultsKey.autoCaptureOnKeyboard)

        if defaults.object(forKey: AppConstants.DefaultsKey.backgroundMonitorEnabled) == nil {
            defaults.set(true, forKey: AppConstants.DefaultsKey.backgroundMonitorEnabled)
        }
        self.backgroundMonitorEnabled = defaults.bool(forKey: AppConstants.DefaultsKey.backgroundMonitorEnabled)
        self.notifyOnBackgroundCapture = defaults.bool(forKey: AppConstants.DefaultsKey.notifyOnBackgroundCapture)

        reloadFromDisk()
        registerDarwinStoreObserver()
    }

    deinit {
        if isObservingDarwinChanges {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterRemoveObserver(
                center,
                Unmanaged.passUnretained(self).toOpaque(),
                CFNotificationName(AppConstants.darwinStoreUpdatedNotification as CFString),
                nil
            )
        }
    }

    // MARK: - Filtering

    func filteredItems(filter: ClipFilter, query: String) -> [ClipboardItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            switch filter {
            case .all:
                break
            case .pinned:
                guard item.isPinned else { return false }
            case .links:
                guard item.kind == .link else { return false }
            }

            if !trimmedQuery.isEmpty {
                return item.text.localizedCaseInsensitiveContains(trimmedQuery)
            }
            return true
        }
    }

    // MARK: - Capture & Pasteboard

    @discardableResult
    func captureFromPasteboard(source: String, force: Bool = false) -> CaptureOutcome {
        let pasteboard = UIPasteboard.general
        let currentChangeCount = pasteboard.changeCount

        if !force && currentChangeCount == lastCapturedChangeCount && !hasPendingBackgroundChange {
            return .unchanged
        }

        // Checking hasStrings/hasURLs avoids reading empty/non-text payloads unnecessarily.
        guard pasteboard.hasStrings || pasteboard.hasURLs else {
            if pasteboard.numberOfItems > 0 {
                // Non-text content (e.g. image); advance changeCount so background checks do not re-poll it.
                lastCapturedChangeCount = currentChangeCount
                hasPendingBackgroundChange = false
            }
            return .emptyOrDenied
        }

        let rawText: String?
        if let string = pasteboard.string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawText = string
        } else if let url = pasteboard.url {
            rawText = url.absoluteString
        } else {
            rawText = nil
        }

        guard let text = rawText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .emptyOrDenied
        }

        lastCapturedChangeCount = currentChangeCount
        hasPendingBackgroundChange = false
        return upsert(text: text, source: source)
    }

    @discardableResult
    func upsert(text: String, source: String, pinOnCreate: Bool = false) -> CaptureOutcome {
        reloadFromDiskSync()

        if let existingIndex = items.firstIndex(where: { $0.text == text }) {
            var existing = items.remove(at: existingIndex)
            existing.updatedAt = Date()
            existing.copyCount += 1
            if pinOnCreate {
                existing.isPinned = true
            }
            items.insert(existing, at: 0)
            sortAndTrim(&items)
            persistAndNotify()
            return .bumped(existing)
        }

        let newItem = ClipboardItem(
            text: text,
            isPinned: pinOnCreate,
            sourceLabel: source
        )
        items.insert(newItem, at: 0)
        sortAndTrim(&items)
        persistAndNotify()
        return .captured(newItem)
    }

    func copyToPasteboard(_ item: ClipboardItem) {
        let pasteboard = UIPasteboard.general
        pasteboard.string = item.text
        lastCapturedChangeCount = pasteboard.changeCount
        hasPendingBackgroundChange = false

        mutateItems { list in
            if let idx = list.firstIndex(where: { $0.id == item.id }) {
                var updated = list.remove(at: idx)
                updated.updatedAt = Date()
                updated.copyCount += 1
                list.insert(updated, at: 0)
            }
        }
    }

    // MARK: - Item Mutations

    func togglePin(_ item: ClipboardItem) {
        mutateItems { list in
            guard let idx = list.firstIndex(where: { $0.id == item.id }) else { return }
            list[idx].isPinned.toggle()
        }
    }

    func updateText(of item: ClipboardItem, to newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutateItems { list in
            guard let idx = list.firstIndex(where: { $0.id == item.id }) else { return }
            list[idx].text = newText
            list[idx].kind = ClipKind.detect(for: newText)
            list[idx].updatedAt = Date()
        }
    }

    func delete(_ item: ClipboardItem) {
        mutateItems { list in
            list.removeAll { $0.id == item.id }
        }
    }

    func clearUnpinned() {
        mutateItems { list in
            list.removeAll { !$0.isPinned }
        }
    }

    func clearAll() {
        mutateItems { list in
            list.removeAll()
        }
    }

    private func mutateItems(_ transform: (inout [ClipboardItem]) -> Void) {
        reloadFromDiskSync()
        transform(&items)
        sortAndTrim(&items)
        persistAndNotify()
    }

    func exportJSONData() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(items)
    }

    // MARK: - Persistence & Cross-Process Sync

    func reloadFromDisk() {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let loaded = self.readItemsFromDisk()
            DispatchQueue.main.async {
                self.items = loaded
            }
        }
    }

    func reloadFromDiskSync() {
        let loaded = ioQueue.sync {
            self.readItemsFromDisk()
        }
        if Thread.isMainThread {
            self.items = loaded
        } else {
            DispatchQueue.main.sync {
                self.items = loaded
            }
        }
    }

    private func trimUnpinnedIfNeededAndPersist() {
        sortAndTrim(&items)
        persistAndNotify()
    }

    private func sortAndTrim(_ array: inout [ClipboardItem]) {
        array.sort { $0.updatedAt > $1.updatedAt }
        var unpinnedCount = 0
        array = array.filter { item in
            if item.isPinned { return true }
            unpinnedCount += 1
            return unpinnedCount <= maxUnpinnedItems
        }
    }

    private func readItemsFromDisk() -> [ClipboardItem] {
        var result: [ClipboardItem] = []
        var coordinatorError: NSError?

        fileCoordinator.coordinate(readingItemAt: storageURL, options: [], error: &coordinatorError) { url in
            guard let data = try? Data(contentsOf: url) else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let decoded = try? decoder.decode([ClipboardItem].self, from: data) {
                result = decoded.sorted { $0.updatedAt > $1.updatedAt }
            }
        }

        return result
    }

    private func persistAndNotify() {
        let snapshot = items
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(snapshot) else { return }

            var coordinatorError: NSError?
            self.fileCoordinator.coordinate(
                writingItemAt: self.storageURL,
                options: .forReplacing,
                error: &coordinatorError
            ) { url in
                try? data.write(to: url, options: .atomic)
            }

            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterPostNotification(
                center,
                CFNotificationName(AppConstants.darwinStoreUpdatedNotification as CFString),
                nil,
                nil,
                true
            )
        }
    }

    private func registerDarwinStoreObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer = observer else { return }
                let store = Unmanaged<ClipboardStore>.fromOpaque(observer).takeUnretainedValue()
                store.reloadFromDisk()
            },
            AppConstants.darwinStoreUpdatedNotification as CFString,
            nil,
            .deliverImmediately
        )
        isObservingDarwinChanges = true
    }
}
