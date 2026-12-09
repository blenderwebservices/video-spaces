import Cocoa

// MARK: - Constants & Enums

enum AppConstants {
    static let appName = "VideoSpaces"
    static var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(short) (\(build))"
    }
    static let videoExtensions: Set<String> = [
        "mp4", "mkv", "mov", "avi", "webm", "flv", "m4v"
    ]
    static let subtitleExtensions: Set<String> = [
        "srt", "vtt", "ass", "ssa", "sub"
    ]
    static let ignoredDirs: Set<String> = [
        ".git", ".svn", ".hg", ".Trash", ".Trashes",
        ".Spotlight-V100", ".fseventsd", ".TemporaryItems",
        "$RECYCLE.BIN", "System Volume Information",
        "node_modules", "__MACOSX"
    ]
    static let hoverPreviewFrameCount = 5
}

enum NavSection: String, CaseIterable {
    case locations
    case tags
    case favorites
    case history
    case settings

    var label: String {
        switch self {
        case .locations: return "Ubicaciones"
        case .tags: return "Etiquetas"
        case .favorites: return "Favoritos"
        case .history: return "Historial"
        case .settings: return "Ajustes"
        }
    }

    var symbolName: String {
        switch self {
        case .locations: return "folder"
        case .tags: return "tag"
        case .favorites: return "heart"
        case .history: return "clock"
        case .settings: return "slider.horizontal.3"
        }
    }
}

enum ViewPerspective: String {
    case grid
    case list
    case gallery
}

enum VideoSortBy: String, CaseIterable {
    case nameAsc
    case nameDesc
    case dateDesc
    case dateAsc
    case sizeDesc
    case sizeAsc
    case durationDesc

    var label: String {
        switch self {
        case .nameAsc: return "Nombre (A–Z)"
        case .nameDesc: return "Nombre (Z–A)"
        case .dateDesc: return "Fecha (Recientes)"
        case .dateAsc: return "Fecha (Antiguos)"
        case .sizeDesc: return "Tamaño (Mayor)"
        case .sizeAsc: return "Tamaño (Menor)"
        case .durationDesc: return "Duración (Mayor)"
        }
    }
}

enum PlayerPreference: String {
    case integrated
    case nativeSystem
}

// MARK: - TagSpaces Palette (Light & Dark)

struct ThemePalette {
    let isDark: Bool
    let sidebarBg: NSColor
    let canvasBg: NSColor
    let surfaceMuted: NSColor
    let border: NSColor
    let textPrimary: NSColor
    let textSecondary: NSColor
    let accent: NSColor
    let accentHover: NSColor
    let accentSoft: NSColor
    let warning: NSColor
    let danger: NSColor

    static let light = ThemePalette(
        isDark: false,
        sidebarBg: NSColor(hex: 0xF3F4F6),
        canvasBg: NSColor(hex: 0xFFFFFF),
        surfaceMuted: NSColor(hex: 0xF9FAFB),
        border: NSColor(hex: 0xE5E7EB),
        textPrimary: NSColor(hex: 0x111827),
        textSecondary: NSColor(hex: 0x6B7280),
        accent: NSColor(hex: 0x10B981),
        accentHover: NSColor(hex: 0x00B894),
        accentSoft: NSColor(hex: 0xD1FAE5),
        warning: NSColor(hex: 0xF59E0B),
        danger: NSColor(hex: 0xEF4444)
    )

    static let dark = ThemePalette(
        isDark: true,
        sidebarBg: NSColor(hex: 0x16181D),
        canvasBg: NSColor(hex: 0x0F1115),
        surfaceMuted: NSColor(hex: 0x1C2026),
        border: NSColor(hex: 0x272B33),
        textPrimary: NSColor(hex: 0xF3F4F6),
        textSecondary: NSColor(hex: 0x9CA3AF),
        accent: NSColor(hex: 0x10B981),
        accentHover: NSColor(hex: 0x00B894),
        accentSoft: NSColor(hex: 0x064E3B),
        warning: NSColor(hex: 0xF59E0B),
        danger: NSColor(hex: 0xEF4444)
    )
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - Data Models

struct ScannedLocation: Equatable {
    var id: Int64
    var name: String
    var rootPath: String
    var createdAtMs: Int64
    var lastScannedAtMs: Int64?
    var isConnected: Bool = true
    var videoCount: Int = 0
    var totalSizeBytes: Int64 = 0
    var totalDurationMs: Int64 = 0

    var isExternalDrive: Bool {
        rootPath.lowercased().hasPrefix("/volumes/")
    }
}

struct VideoItem: Equatable {
    var id: Int64
    var locationId: Int64
    var filePath: String
    var folderPath: String
    var fileName: String
    var fileExtension: String
    var sizeBytes: Int64
    var durationMs: Int64?
    var width: Int?
    var height: Int?
    var codec: String?
    var thumbnailPath: String?
    var previewPaths: [String]
    var modifiedAtMs: Int64?
    var indexedAtMs: Int64?
    var isFavorite: Bool
    var lastPlayedAtMs: Int64?
    var playCount: Int
    var tagIds: [Int64]
    var subtitlePaths: [String] = []

    var hasSubtitles: Bool { !subtitlePaths.isEmpty }

    var formatBadge: String {
        fileExtension.replacingOccurrences(of: ".", with: "").uppercased()
    }

    var resolutionBadge: String {
        AppFormatters.resolutionBadge(width: width, height: height)
    }

    var formattedDuration: String {
        AppFormatters.formatDuration(durationMs)
    }

    var formattedSize: String {
        AppFormatters.formatBytes(sizeBytes)
    }

    var needsProbe: Bool {
        durationMs == nil || thumbnailPath == nil || (thumbnailPath?.isEmpty ?? true)
    }
}

struct FolderNode: Equatable {
    let name: String
    let path: String
    let locationId: Int64
    let directVideoCount: Int
    let totalVideoCount: Int
    let children: [FolderNode]

    var hasChildren: Bool { !children.isEmpty }
}

struct VideoTag: Equatable {
    var id: Int64
    var name: String
    var colorHex: UInt32
}

struct AppSettings: Equatable {
    var darkMode: Bool = false
    var playerPreference: PlayerPreference = .integrated
    var defaultPerspective: ViewPerspective = .grid
    var hoverScrubbingEnabled: Bool = true
    var includeSubfoldersInView: Bool = false
    var closePlayerOnQueueEnd: Bool = true
}

struct ScanProgress: Equatable {
    var isScanning: Bool = false
    var locationName: String = ""
    var phaseLabel: String = ""
    var discoveredVideos: Int = 0
    var processedVideos: Int = 0
    var currentFileName: String = ""
    var isCancelling: Bool = false

    static let idle = ScanProgress()

    var fraction: Double? {
        guard isScanning, discoveredVideos > 0 else { return nil }
        return min(1.0, max(0.0, Double(processedVideos) / Double(discoveredVideos)))
    }
}

struct ProbeEstimate: Equatable {
    let videoCount: Int
    let hoverEnabled: Bool
    let estimatedBytes: Int64
    let estimatedSeconds: Double
    let availableDiskBytes: Int64

    var hasEnoughSpace: Bool {
        availableDiskBytes <= 0 || estimatedBytes < Int64(Double(availableDiskBytes) * 0.85)
    }

    var isHeavy: Bool {
        videoCount > 300 || estimatedSeconds > 60 || !hasEnoughSpace
    }
}

struct NavigationEntry: Equatable {
    var section: NavSection
    var locationId: Int64?
    var folderPath: String?
}

// MARK: - Formatters

enum AppFormatters {
    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "dd/MM/yyyy HH:mm"
        return df
    }()

    private static let shortDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "dd MMM yyyy"
        return df
    }()

    static func formatDuration(_ durationMs: Int64?) -> String {
        guard let ms = durationMs, ms > 0 else { return "--:--" }
        let totalSec = Int((Double(ms) / 1000.0).rounded())
        let h = totalSec / 3600
        let m = (totalSec % 3600) / 60
        let s = totalSec % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var val = Double(bytes)
        var idx = 0
        while val >= 1024.0 && idx < units.count - 1 {
            val /= 1024.0
            idx += 1
        }
        if idx <= 1 { return String(format: "%.0f %@", val, units[idx]) }
        if idx == 2 { return String(format: "%.1f %@", val, units[idx]) }
        return String(format: "%.2f %@", val, units[idx])
    }

    static func resolutionBadge(width: Int?, height: Int?) -> String {
        guard let w = width, let h = height, w > 0, h > 0 else { return "" }
        let maxDim = max(w, h)
        let minDim = min(w, h)
        if maxDim >= 7600 || minDim >= 4300 { return "8K" }
        if maxDim >= 3800 || minDim >= 2100 { return "4K" }
        if maxDim >= 2500 || minDim >= 1400 { return "1440p" }
        if maxDim >= 1900 || minDim >= 1040 { return "1080p" }
        if maxDim >= 1260 || minDim >= 700 { return "720p" }
        if minDim >= 460 { return "480p" }
        return "SD"
    }

    static func resolutionDimensions(width: Int?, height: Int?) -> String {
        guard let w = width, let h = height, w > 0, h > 0 else { return "—" }
        return "\(w)x\(h)"
    }

    static func formatDate(_ ms: Int64?) -> String {
        guard let ms = ms else { return "—" }
        return dateFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }

    static func formatShortDate(_ ms: Int64?) -> String {
        guard let ms = ms else { return "—" }
        return shortDateFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }

    static func formatEta(_ seconds: Double) -> String {
        let total = max(1, Int(seconds.rounded()))
        if total < 60 {
            return "~\(total) seg"
        }
        let mins = total / 60
        if mins < 60 {
            return "~\(mins) min"
        }
        let hrs = mins / 60
        let remMins = mins % 60
        return remMins > 0 ? "~\(hrs) h \(remMins) min" : "~\(hrs) h"
    }
}
