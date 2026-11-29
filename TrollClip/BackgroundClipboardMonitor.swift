import AVFoundation
import Combine
import Foundation
import UIKit
import UserNotifications

final class BackgroundClipboardMonitor: ObservableObject {
    static let shared = BackgroundClipboardMonitor()

    @Published private(set) var isBackgroundMonitorActive = false
    @Published private(set) var backgroundEventsDetected = 0
    @Published private(set) var lastStatusMessage = "Listo"

    private var audioPlayer: AVAudioPlayer?
    private var darwinToken: Int32 = 0
    private var isDarwinRegistered = false
    private var pendingDarwinWorkItem: DispatchWorkItem?
    private var changeCountTimer: Timer?
    private var lastNotificationDate: Date = .distantPast
    private var cancellables = Set<AnyCancellable>()
    private let store = ClipboardStore.shared

    private init() {
        NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.captureOnForeground(source: "App")
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.captureOnForeground(source: "App")
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                self?.handleAudioInterruption(notification)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self, self.store.backgroundMonitorEnabled else { return }
                self.startSilentAudioSession()
            }
            .store(in: &cancellables)

        if store.backgroundMonitorEnabled {
            startBackgroundMonitor()
        }
    }

    deinit {
        stopBackgroundMonitor()
    }

    @discardableResult
    func captureOnForeground(source: String = "App", force: Bool = false) -> CaptureOutcome {
        let outcome = store.captureFromPasteboard(source: source, force: force)
        switch outcome {
        case .captured:
            lastStatusMessage = "Nuevo elemento guardado"
        case .bumped:
            lastStatusMessage = "Elemento actualizado al inicio"
        case .unchanged, .emptyOrDenied:
            break
        }
        return outcome
    }

    func setBackgroundMonitorEnabled(_ enabled: Bool) {
        store.backgroundMonitorEnabled = enabled
        if enabled {
            startBackgroundMonitor()
        } else {
            stopBackgroundMonitor()
        }
    }

    func requestNotificationPermission(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }

    // MARK: - Background Audio + Darwin Notification + Lightweight ChangeCount Check

    private func startBackgroundMonitor() {
        guard !isBackgroundMonitorActive else { return }

        startSilentAudioSession()
        registerDarwinClipboardObserver()
        startChangeCountHeartbeat()

        isBackgroundMonitorActive = true
        lastStatusMessage = "Captura automática activa"
    }

    private func startSilentAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let wavURL = try ensureSilentWavFile()
            let player = try AVAudioPlayer(contentsOf: wavURL)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            player.play()
            self.audioPlayer = player
        } catch {
            lastStatusMessage = "No se pudo iniciar audio silencioso: \(error.localizedDescription)"
        }
    }

    private func startChangeCountHeartbeat() {
        changeCountTimer?.invalidate()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self = self, self.store.backgroundMonitorEnabled else { return }
            let currentCount = UIPasteboard.general.changeCount
            if currentCount != self.store.lastCapturedChangeCount {
                self.scheduleDarwinClipboardRead()
            }
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        changeCountTimer = timer
    }

    private func stopBackgroundMonitor() {
        pendingDarwinWorkItem?.cancel()
        pendingDarwinWorkItem = nil
        changeCountTimer?.invalidate()
        changeCountTimer = nil

        audioPlayer?.stop()
        audioPlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        if isDarwinRegistered {
            notify_cancel(darwinToken)
            darwinToken = 0
            isDarwinRegistered = false
        }

        isBackgroundMonitorActive = false
        lastStatusMessage = "Monitor en 2º plano desactivado"
    }

    private func registerDarwinClipboardObserver() {
        guard !isDarwinRegistered else { return }

        let status = AppConstants.darwinClipboardChangedNotification.withCString { cName in
            notify_register_dispatch(cName, &darwinToken, DispatchQueue.main) { [weak self] _ in
                self?.scheduleDarwinClipboardRead()
            }
        }

        if status == UInt32(NOTIFY_STATUS_OK) {
            isDarwinRegistered = true
        }
    }

    private func scheduleDarwinClipboardRead() {
        pendingDarwinWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.handleDarwinClipboardNotification()
        }
        pendingDarwinWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: item)
    }

    private func handleDarwinClipboardNotification() {
        let appState = UIApplication.shared.applicationState
        let source = appState == .active ? "App" : "Automático"
        let outcome = store.captureFromPasteboard(source: source, force: false)

        switch outcome {
        case .captured, .bumped:
            backgroundEventsDetected += 1
            lastStatusMessage = "Capturado automáticamente"
        case .emptyOrDenied where appState != .active:
            backgroundEventsDetected += 1
            store.hasPendingBackgroundChange = true
            lastStatusMessage = "Cambio detectado (pendiente de lectura)"
            if store.notifyOnBackgroundCapture {
                sendCapturePromptNotificationIfNeeded()
            }
        case .unchanged, .emptyOrDenied:
            break
        }
    }

    private func sendCapturePromptNotificationIfNeeded() {
        let now = Date()
        guard now.timeIntervalSince(lastNotificationDate) > 2.0 else { return }
        lastNotificationDate = now

        let content = UNMutableNotificationContent()
        content.title = "Nuevo texto copiado"
        content.body = "Toca para guardarlo en TrollClip."
        content.userInfo = ["action": "capture"]

        let request = UNNotificationRequest(
            identifier: "trollclip.capture.\(Int(now.timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard store.backgroundMonitorEnabled,
              let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        if type == .ended {
            try? AVAudioSession.sharedInstance().setActive(true)
            audioPlayer?.play()
        }
    }

    private func ensureSilentWavFile() throws -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let fileURL = caches.appendingPathComponent("trollclip_silence.wav")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            return fileURL
        }

        let sampleRate: UInt32 = 8000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let durationSeconds: UInt32 = 1
        let dataSize = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8) * durationSeconds
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)

        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.appendLittleEndian(UInt32(36) + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.appendLittleEndian(UInt32(16))
        data.appendLittleEndian(UInt16(1)) // PCM
        data.appendLittleEndian(channels)
        data.appendLittleEndian(sampleRate)
        data.appendLittleEndian(byteRate)
        data.appendLittleEndian(blockAlign)
        data.appendLittleEndian(bitsPerSample)
        data.append(contentsOf: Array("data".utf8))
        data.appendLittleEndian(dataSize)
        data.append(Data(count: Int(dataSize)))

        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { bytes in
            append(contentsOf: bytes)
        }
    }
}
