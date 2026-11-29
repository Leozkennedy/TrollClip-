import Foundation

enum ClipKind: String, Codable, CaseIterable {
    case text
    case link
    case email
    case phone

    var label: String {
        switch self {
        case .text: return "Texto"
        case .link: return "Enlace"
        case .email: return "Correo"
        case .phone: return "Teléfono"
        }
    }

    var systemImage: String {
        switch self {
        case .text: return "doc.on.doc"
        case .link: return "link"
        case .email: return "envelope"
        case .phone: return "phone"
        }
    }

    static func detect(for rawText: String) -> ClipKind {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .text }

        // Only classify as link/email/phone when the entire clip represents a single item.
        if !trimmed.contains("\n"), trimmed.count <= 2048 {
            if let detector = try? NSDataDetector(
                types: NSTextCheckingResult.CheckingType.link.rawValue
                    | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
            ) {
                let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
                let matches = detector.matches(in: trimmed, options: [], range: range)
                if let match = matches.first, match.range.length == range.length {
                    if match.resultType == .phoneNumber {
                        return .phone
                    }
                    if let url = match.url {
                        if url.scheme?.lowercased() == "mailto" {
                            return .email
                        }
                        return .link
                    }
                }
            }
        }

        return .text
    }
}

struct ClipboardItem: Identifiable, Codable, Equatable {
    let id: UUID
    var text: String
    var kind: ClipKind
    let createdAt: Date
    var updatedAt: Date
    var isPinned: Bool
    var sourceLabel: String
    var copyCount: Int

    init(
        id: UUID = UUID(),
        text: String,
        kind: ClipKind? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        isPinned: Bool = false,
        sourceLabel: String = "App",
        copyCount: Int = 1
    ) {
        self.id = id
        self.text = text
        self.kind = kind ?? ClipKind.detect(for: text)
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isPinned = isPinned
        self.sourceLabel = sourceLabel
        self.copyCount = copyCount
    }

    var previewText: String {
        text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    var detectedURL: URL? {
        guard kind == .link else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        return URL(string: "https://\(trimmed)")
    }

    var relativeDateText: String {
        Self.relativeFormatter.localizedString(for: updatedAt, relativeTo: Date())
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "es")
        formatter.unitsStyle = .abbreviated
        return formatter
    }()
}
