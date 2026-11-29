import Combine
import Foundation
import UIKit

struct AppUpdateInfo: Identifiable, Equatable {
    let buildNumber: Int
    let title: String
    let tagName: String
    let tipaURL: URL

    var id: String { tagName }
}

private struct GitHubReleaseResponse: Decodable {
    let tagName: String
    let name: String?
    let assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case assets
    }
}

private struct GitHubAsset: Decodable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var availableUpdate: AppUpdateInfo?
    @Published private(set) var isChecking = false
    @Published private(set) var statusMessage: String?
    @Published var dismissedTag: String?
    @Published var failedInstallUpdate: AppUpdateInfo?

    private var lastAutoCheckDate: Date = .distantPast
    private let autoCheckInterval: TimeInterval = 1800 // 30 minutes

    var currentBuildNumber: Int {
        let raw = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return Int(raw) ?? 1
    }

    var currentVersionLabel: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        return "\(short) (Build #\(currentBuildNumber))"
    }

    var shouldShowBanner: Bool {
        guard let update = availableUpdate else { return false }
        return dismissedTag != update.tagName
    }

    private init() {}

    func checkForUpdatesIfNeeded() {
        let now = Date()
        guard now.timeIntervalSince(lastAutoCheckDate) >= autoCheckInterval else { return }
        lastAutoCheckDate = now
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool) {
        guard !isChecking, let url = URL(string: AppConstants.latestReleaseAPIURL) else { return }

        isChecking = true
        if userInitiated {
            statusMessage = "Buscando actualizaciones..."
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TrollClip-iOS", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isChecking = false

                if let error = error {
                    if userInitiated {
                        self.statusMessage = "Error de red: \(error.localizedDescription)"
                    }
                    return
                }

                if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                    if userInitiated {
                        self.statusMessage = "Aún no hay Releases publicadas en GitHub."
                    }
                    return
                }

                guard let data = data,
                      let release = try? JSONDecoder().decode(GitHubReleaseResponse.self, from: data),
                      let tipaAsset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".tipa") }),
                      let tipaURL = URL(string: tipaAsset.browserDownloadURL) else {
                    if userInitiated {
                        self.statusMessage = "No se encontró el archivo .tipa en la última Release."
                    }
                    return
                }

                let remoteBuild = Self.parseBuildNumber(from: release.tagName)
                if remoteBuild > self.currentBuildNumber {
                    let info = AppUpdateInfo(
                        buildNumber: remoteBuild,
                        title: release.name ?? "Build #\(remoteBuild)",
                        tagName: release.tagName,
                        tipaURL: tipaURL
                    )
                    self.availableUpdate = info
                    self.statusMessage = "Nueva versión disponible: Build #\(remoteBuild)"
                } else {
                    self.availableUpdate = nil
                    if userInitiated {
                        self.statusMessage = "Ya tienes la última versión (Build #\(self.currentBuildNumber))."
                    }
                }
            }
        }.resume()
    }

    func installUpdateInTrollStore(_ update: AppUpdateInfo) {
        var components = URLComponents(string: "apple-magnifier://install")
        components?.queryItems = [
            URLQueryItem(name: "url", value: update.tipaURL.absoluteString)
        ]

        guard let trollStoreURL = components?.url else {
            failedInstallUpdate = update
            return
        }

        UIApplication.shared.open(trollStoreURL, options: [:]) { [weak self] success in
            if !success {
                DispatchQueue.main.async {
                    self?.failedInstallUpdate = update
                }
            }
        }
    }

    func dismissBanner() {
        dismissedTag = availableUpdate?.tagName
    }

    private static func parseBuildNumber(from tag: String) -> Int {
        let numericParts = tag.split(whereSeparator: { !$0.isNumber })
        if let lastPart = numericParts.last, let value = Int(lastPart) {
            return value
        }
        return 0
    }
}
