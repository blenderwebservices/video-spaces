import AVFoundation
import Cocoa
import CryptoKit
import Foundation

// MARK: - Immersive Folder Tree Builder

enum FolderTreeBuilder {
    private final class MutableNode {
        let name: String
        let path: String
        let locationId: Int64
        var directCount = 0
        var totalCount = 0
        var children: [String: MutableNode] = [:]

        init(name: String, path: String, locationId: Int64) {
            self.name = name
            self.path = path
            self.locationId = locationId
        }

        func toImmutableChildren() -> [FolderNode] {
            children.values
                .filter { $0.totalCount > 0 }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                .map {
                    FolderNode(
                        name: $0.name,
                        path: $0.path,
                        locationId: $0.locationId,
                        directVideoCount: $0.directCount,
                        totalVideoCount: $0.totalCount,
                        children: $0.toImmutableChildren()
                    )
                }
        }
    }

    static func build(for location: ScannedLocation, videos: [VideoItem]) -> [FolderNode] {
        let normalizedRoot = (location.rootPath as NSString).standardizingPath
        let rootNode = MutableNode(name: location.name, path: normalizedRoot, locationId: location.id)

        for video in videos where video.locationId == location.id {
            let folder = (video.folderPath as NSString).standardizingPath
            if folder == normalizedRoot {
                rootNode.directCount += 1
                rootNode.totalCount += 1
                continue
            }
            let prefix = normalizedRoot.hasSuffix("/") ? normalizedRoot : normalizedRoot + "/"
            guard folder.hasPrefix(prefix) else { continue }
            let rel = String(folder.dropFirst(prefix.count))
            let segments = rel.split(separator: "/").map(String.init)
            guard !segments.isEmpty else { continue }

            rootNode.totalCount += 1
            var current = rootNode
            var runningPath = normalizedRoot
            for (idx, seg) in segments.enumerated() {
                runningPath = (runningPath as NSString).appendingPathComponent(seg)
                let child = current.children[seg] ?? {
                    let n = MutableNode(name: seg, path: runningPath, locationId: location.id)
                    current.children[seg] = n
                    return n
                }()
                child.totalCount += 1
                if idx == segments.count - 1 {
                    child.directCount += 1
                }
                current = child
            }
        }

        return rootNode.toImmutableChildren()
    }
}

// MARK: - Recursive Video Scanner

enum VideoScanner {
    static func scanDirectory(
        locationId: Int64,
        rootPath: String,
        isCancelled: () -> Bool,
        onProgress: (Int, String) -> Void
    ) -> [VideoItem] {
        let fm = FileManager.default
        let normalizedRoot = (rootPath as NSString).standardizingPath
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: normalizedRoot, isDirectory: &isDir), isDir.boolValue else {
            return []
        }

        var discovered: [VideoItem] = []
        var stack: [URL] = [URL(fileURLWithPath: normalizedRoot)]
        var visited = Set<String>()
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey]

        while let dirURL = stack.popLast() {
            if isCancelled() { break }
            let resolved = dirURL.resolvingSymlinksInPath().path
            if !visited.insert(resolved).inserted { continue }

            guard let entries = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            ) else { continue }

            var videosInDir: [(stemLower: String, item: VideoItem)] = []
            var subtitlesInDir: [(stemLower: String, fullPath: String)] = []

            for url in entries {
                if isCancelled() { break }
                let name = url.lastPathComponent
                if name.hasPrefix(".") { continue }

                guard let vals = try? url.resourceValues(forKeys: Set(keys)) else { continue }
                if vals.isDirectory == true {
                    if !AppConstants.ignoredDirs.contains(name) {
                        stack.append(url)
                    }
                } else if vals.isRegularFile == true {
                    let ext = url.pathExtension.lowercased()
                    let fullPath = (url.path as NSString).standardizingPath
                    if AppConstants.subtitleExtensions.contains(ext) {
                        let stemLower = url.deletingPathExtension().lastPathComponent.lowercased()
                        subtitlesInDir.append((stemLower, fullPath))
                        continue
                    }
                    guard AppConstants.videoExtensions.contains(ext) else { continue }
                    let size = Int64(vals.fileSize ?? 0)
                    guard size > 0 else { continue }

                    let folderPath = (fullPath as NSString).deletingLastPathComponent
                    let modMs = vals.contentModificationDate.map { Int64($0.timeIntervalSince1970 * 1000) }
                    let stemLower = url.deletingPathExtension().lastPathComponent.lowercased()

                    videosInDir.append((stemLower, VideoItem(
                        id: 0,
                        locationId: locationId,
                        filePath: fullPath,
                        folderPath: folderPath,
                        fileName: name,
                        fileExtension: ".\(ext)",
                        sizeBytes: size,
                        durationMs: nil,
                        width: nil,
                        height: nil,
                        codec: nil,
                        thumbnailPath: nil,
                        previewPaths: [],
                        modifiedAtMs: modMs,
                        indexedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                        isFavorite: false,
                        lastPlayedAtMs: nil,
                        playCount: 0,
                        tagIds: []
                    )))
                }
            }

            for (stemLower, var item) in videosInDir {
                if !subtitlesInDir.isEmpty {
                    item.subtitlePaths = SubtitleService.matchSubtitles(videoStemLower: stemLower, candidates: subtitlesInDir)
                }
                discovered.append(item)
                if discovered.count == 1 || discovered.count % 5 == 0 {
                    onProgress(discovered.count, item.fileName)
                }
            }
        }
        onProgress(discovered.count, "")
        return discovered
    }
}

// MARK: - Media Probe & Thumbnail Cache (AVFoundation + optional FFmpeg/FFprobe)

struct MediaProbeResult {
    var durationMs: Int64?
    var width: Int?
    var height: Int?
    var codec: String?
    var thumbnailPath: String?
    var previewPaths: [String] = []
}

final class MediaProbeService {
    let cacheDir: URL
    private var ffmpegPath: String?
    private var ffprobePath: String?
    private var checkedBinaries = false

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.cacheDir = appSupport.appendingPathComponent("VideoSpaces/thumbnails_cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func getCacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func clearCache() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
    }

    func availableDiskSpaceBytes() -> Int64 {
        if let vals = try? cacheDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) {
            if let important = vals.volumeAvailableCapacityForImportantUsage, important > 0 {
                return important
            }
            if let cap = vals.volumeAvailableCapacity, cap > 0 {
                return Int64(cap)
            }
        }
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: cacheDir.path),
           let free = attrs[.systemFreeSize] as? NSNumber {
            return free.int64Value
        }
        return 0
    }

    func estimateProbe(count: Int, hoverEnabled: Bool) -> ProbeEstimate {
        let perVideoBytes: Int64 = hoverEnabled ? 130_000 : 28_000
        let perVideoSeconds: Double = hoverEnabled ? 0.35 : 0.14
        return ProbeEstimate(
            videoCount: count,
            hoverEnabled: hoverEnabled,
            estimatedBytes: Int64(count) * perVideoBytes,
            estimatedSeconds: Double(count) * perVideoSeconds,
            availableDiskBytes: availableDiskSpaceBytes()
        )
    }

    private func detectFfmpeg() {
        guard !checkedBinaries else { return }
        checkedBinaries = true
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
            let ff = "\(dir)/ffmpeg"
            let fp = "\(dir)/ffprobe"
            if ffmpegPath == nil, FileManager.default.isExecutableFile(atPath: ff) { ffmpegPath = ff }
            if ffprobePath == nil, FileManager.default.isExecutableFile(atPath: fp) { ffprobePath = fp }
        }
    }

    private func cacheKey(for item: VideoItem) -> String {
        let raw = "\(item.filePath)|\(item.sizeBytes)|\(item.modifiedAtMs ?? 0)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func probeVideo(_ item: VideoItem, generateHoverPreviews: Bool) -> MediaProbeResult {
        guard FileManager.default.fileExists(atPath: item.filePath) else {
            return MediaProbeResult()
        }
        detectFfmpeg()
        let key = cacheKey(for: item)

        // 1. Native AVFoundation extraction (ultrafast for MP4, MOV, M4V, zero external deps)
        let avResult = probeWithAVFoundation(item: item, key: key, generateHoverPreviews: generateHoverPreviews)
        if avResult.thumbnailPath != nil || avResult.durationMs != nil {
            return avResult
        }

        // 2. Fallback to ffmpeg/ffprobe if available (for MKV, AVI, WebM, FLV)
        if let ff = ffmpegPath, let fp = ffprobePath {
            return probeWithFfmpeg(item: item, key: key, ffmpeg: ff, ffprobe: fp, generateHoverPreviews: generateHoverPreviews)
        }

        return avResult
    }

    private func probeWithAVFoundation(item: VideoItem, key: String, generateHoverPreviews: Bool) -> MediaProbeResult {
        let url = URL(fileURLWithPath: item.filePath)
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let durationSec = CMTimeGetSeconds(asset.duration)
        let durationMs: Int64? = (durationSec.isFinite && durationSec > 0) ? Int64((durationSec * 1000.0).rounded()) : nil

        var width: Int?
        var height: Int?
        var codec: String?

        if let videoTrack = asset.tracks(withMediaType: .video).first {
            let size = videoTrack.naturalSize.applying(videoTrack.preferredTransform)
            width = Int(abs(size.width).rounded())
            height = Int(abs(size.height).rounded())

            if let desc = videoTrack.formatDescriptions.first {
                let mediaSubType = CMFormatDescriptionGetMediaSubType(desc as! CMFormatDescription)
                codec = fourCCString(mediaSubType)
            }
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 360)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1.5, preferredTimescale: 600)

        let mainURL = cacheDir.appendingPathComponent("\(key)_main.jpg")
        var savedMain: String?

        if FileManager.default.fileExists(atPath: mainURL.path) {
            savedMain = mainURL.path
        } else {
            let seekSec = (durationSec.isFinite && durationSec > 1.0) ? durationSec * 0.15 : 0.0
            let cmTime = CMTime(seconds: seekSec, preferredTimescale: 600)
            if let cgImg = try? generator.copyCGImage(at: cmTime, actualTime: nil),
               saveJPEG(cgImage: cgImg, to: mainURL, quality: 0.78) {
                savedMain = mainURL.path
            }
        }

        var previews: [String] = []
        if generateHoverPreviews, durationSec.isFinite, durationSec >= 2.0 {
            let previewGen = AVAssetImageGenerator(asset: asset)
            previewGen.appliesPreferredTrackTransform = true
            previewGen.maximumSize = CGSize(width: 360, height: 240)
            previewGen.requestedTimeToleranceBefore = CMTime(seconds: 1.0, preferredTimescale: 600)
            previewGen.requestedTimeToleranceAfter = CMTime(seconds: 1.0, preferredTimescale: 600)

            let count = AppConstants.hoverPreviewFrameCount
            for i in 0..<count {
                let pURL = cacheDir.appendingPathComponent("\(key)_p\(i).jpg")
                if FileManager.default.fileExists(atPath: pURL.path) {
                    previews.append(pURL.path)
                    continue
                }
                let ratio = (Double(i) + 0.5) / Double(count)
                let t = CMTime(seconds: durationSec * ratio, preferredTimescale: 600)
                if let cgImg = try? previewGen.copyCGImage(at: t, actualTime: nil),
                   saveJPEG(cgImage: cgImg, to: pURL, quality: 0.72) {
                    previews.append(pURL.path)
                }
            }
        }

        return MediaProbeResult(
            durationMs: durationMs,
            width: width,
            height: height,
            codec: codec,
            thumbnailPath: savedMain,
            previewPaths: previews
        )
    }

    private func probeWithFfmpeg(item: VideoItem, key: String, ffmpeg: String, ffprobe: String, generateHoverPreviews: Bool) -> MediaProbeResult {
        var durationMs: Int64?
        var width: Int?
        var height: Int?
        var codec: String?

        if let out = runProcess(ffprobe, ["-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", item.filePath]),
           let data = out.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let format = json["format"] as? [String: Any],
               let dStr = format["duration"] as? String,
               let secs = Double(dStr), secs > 0 {
                durationMs = Int64((secs * 1000.0).rounded())
            }
            if let streams = json["streams"] as? [[String: Any]] {
                for s in streams where (s["codec_type"] as? String) == "video" {
                    width = s["width"] as? Int
                    height = s["height"] as? Int
                    codec = (s["codec_name"] as? String)?.uppercased()
                    break
                }
            }
        }

        let durationSec = Double(durationMs ?? 10_000) / 1000.0
        let mainURL = cacheDir.appendingPathComponent("\(key)_main.jpg")
        var savedMain: String?
        if FileManager.default.fileExists(atPath: mainURL.path) {
            savedMain = mainURL.path
        } else {
            let seek = max(0, durationSec * 0.15)
            _ = runProcess(ffmpeg, ["-y", "-ss", String(format: "%.2f", seek), "-i", item.filePath, "-vframes", "1", "-vf", "scale=480:-2", "-q:v", "4", mainURL.path])
            if FileManager.default.fileExists(atPath: mainURL.path) { savedMain = mainURL.path }
        }

        var previews: [String] = []
        if generateHoverPreviews, durationSec >= 2.0 {
            let count = AppConstants.hoverPreviewFrameCount
            for i in 0..<count {
                let pURL = cacheDir.appendingPathComponent("\(key)_p\(i).jpg")
                if FileManager.default.fileExists(atPath: pURL.path) {
                    previews.append(pURL.path)
                    continue
                }
                let seek = durationSec * ((Double(i) + 0.5) / Double(count))
                _ = runProcess(ffmpeg, ["-y", "-ss", String(format: "%.2f", seek), "-i", item.filePath, "-vframes", "1", "-vf", "scale=360:-2", "-q:v", "5", pURL.path])
                if FileManager.default.fileExists(atPath: pURL.path) { previews.append(pURL.path) }
            }
        }

        return MediaProbeResult(
            durationMs: durationMs,
            width: width,
            height: height,
            codec: codec,
            thumbnailPath: savedMain,
            previewPaths: previews
        )
    }

    private func runProcess(_ executable: String, _ args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func saveJPEG(cgImage: CGImage, to url: URL, quality: CGFloat) -> Bool {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func fourCCString(_ code: FourCharCode) -> String {
        switch code {
        case kCMVideoCodecType_H264: return "H264"
        case kCMVideoCodecType_HEVC: return "HEVC"
        case kCMVideoCodecType_AppleProRes422, kCMVideoCodecType_AppleProRes4444: return "PRORES"
        case kCMVideoCodecType_VP9: return "VP9"
        case kCMVideoCodecType_AV1: return "AV1"
        default:
            let bytes: [UInt8] = [
                UInt8((code >> 24) & 0xFF),
                UInt8((code >> 16) & 0xFF),
                UInt8((code >> 8) & 0xFF),
                UInt8(code & 0xFF)
            ]
            return String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces).uppercased() ?? "VIDEO"
        }
    }
}

// MARK: - Subtitles Discovery & Multi-Format Parser (.srt, .vtt, .ass, .ssa, .sub)

struct SubtitleCue {
    let startSec: Double
    let endSec: Double
    let text: String
}

enum SubtitleService {
    static func matchSubtitles(videoStemLower: String, candidates: [(stemLower: String, fullPath: String)]) -> [String] {
        candidates
            .filter { cand in
                cand.stemLower == videoStemLower
                    || cand.stemLower.hasPrefix(videoStemLower + ".")
                    || cand.stemLower.hasPrefix(videoStemLower + "_")
                    || cand.stemLower.hasPrefix(videoStemLower + "-")
            }
            .map { $0.fullPath }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static func findSubtitles(forVideoPath videoPath: String) -> [String] {
        let videoURL = URL(fileURLWithPath: videoPath)
        let dirURL = videoURL.deletingLastPathComponent()
        let stemLower = videoURL.deletingPathExtension().lastPathComponent.lowercased()
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var candidates: [(String, String)] = []
        for url in entries {
            let ext = url.pathExtension.lowercased()
            guard AppConstants.subtitleExtensions.contains(ext) else { continue }
            let subStem = url.deletingPathExtension().lastPathComponent.lowercased()
            candidates.append((subStem, (url.path as NSString).standardizingPath))
        }
        return matchSubtitles(videoStemLower: stemLower, candidates: candidates)
    }

    static func parse(filePath: String) -> [SubtitleCue] {
        guard let raw = readTextWithFallback(at: filePath) else { return [] }
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let ext = (filePath as NSString).pathExtension.lowercased()

        switch ext {
        case "srt":
            return parseSRTOrVTT(normalized, isVTT: false)
        case "vtt":
            return parseSRTOrVTT(normalized, isVTT: true)
        case "ass", "ssa":
            return parseASS(normalized)
        case "sub":
            return parseSUB(normalized)
        default:
            return parseSRTOrVTT(normalized, isVTT: false)
        }
    }

    static func activeCueText(in cues: [SubtitleCue], at seconds: Double) -> String? {
        guard !cues.isEmpty, seconds.isFinite else { return nil }
        var lo = 0
        var hi = cues.count - 1
        var candidateIdx: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].startSec <= seconds {
                candidateIdx = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        guard let idx = candidateIdx else { return nil }
        // Check a small window backwards in case overlapping cues exist
        var activeLines: [String] = []
        var j = idx
        while j >= 0 && idx - j < 5 {
            if cues[j].startSec <= seconds && seconds <= cues[j].endSec {
                activeLines.insert(cues[j].text, at: 0)
            }
            j -= 1
        }
        return activeLines.isEmpty ? nil : activeLines.joined(separator: "\n")
    }

    private static func readTextWithFallback(at path: String) -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        for enc: String.Encoding in [.utf8, .utf16, .windowsCP1252, .isoLatin1] {
            if let s = String(data: data, encoding: enc) {
                return s.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            }
        }
        return nil
    }

    private static func parseSRTOrVTT(_ text: String, isVTT: Bool) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let blocks = text.components(separatedBy: "\n\n")
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard !lines.isEmpty else { continue }
            var idx = 0
            if isVTT && (lines[0].hasPrefix("WEBVTT") || lines[0].hasPrefix("NOTE") || lines[0].hasPrefix("STYLE")) {
                continue
            }
            if !lines[idx].contains("-->") {
                idx += 1
            }
            guard idx < lines.count, lines[idx].contains("-->") else { continue }
            let parts = lines[idx].components(separatedBy: "-->")
            guard parts.count >= 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1].split(separator: " ").first.map(String.init) ?? parts[1]) else {
                continue
            }
            let bodyLines = lines[(idx + 1)...].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let clean = stripMarkupTags(bodyLines.joined(separator: "\n")).trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                cues.append(SubtitleCue(startSec: start, endSec: end, text: clean))
            }
        }
        return cues.sorted { $0.startSec < $1.startSec }
    }

    private static func parseASS(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var startIdx = 1
        var endIdx = 2
        var textIdx = 9

        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("format:") {
                let cols = line.dropFirst(7).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                if let s = cols.firstIndex(of: "start") { startIdx = s }
                if let e = cols.firstIndex(of: "end") { endIdx = e }
                if let t = cols.firstIndex(of: "text") { textIdx = t }
                continue
            }
            guard line.lowercased().hasPrefix("dialogue:") else { continue }
            let payload = String(line.dropFirst(9))
            let fields = splitCommaLimit(payload, maxFields: textIdx + 1)
            guard fields.count > textIdx,
                  let start = parseTimestamp(fields[startIdx]),
                  let end = parseTimestamp(fields[endIdx]) else { continue }
            let rawText = fields[textIdx]
                .replacingOccurrences(of: "\\N", with: "\n")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\h", with: " ")
            let clean = stripASSTags(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                cues.append(SubtitleCue(startSec: start, endSec: end, text: clean))
            }
        }
        return cues.sorted { $0.startSec < $1.startSec }
    }

    private static func parseSUB(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let fps = 23.976
        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            // MicroDVD: {startFrame}{endFrame}Text
            if line.hasPrefix("{"), let r1 = line.range(of: "}{") {
                let sStr = String(line[line.index(after: line.startIndex)..<r1.lowerBound])
                let rest = line[r1.upperBound...]
                if let r2 = rest.firstIndex(of: "}") {
                    let eStr = String(rest[..<r2])
                    if let sf = Double(sStr), let ef = Double(eStr) {
                        let body = String(rest[rest.index(after: r2)...])
                            .replacingOccurrences(of: "|", with: "\n")
                        let clean = stripASSTags(body).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty {
                            cues.append(SubtitleCue(startSec: sf / fps, endSec: ef / fps, text: clean))
                        }
                    }
                }
            }
        }
        return cues.sorted { $0.startSec < $1.startSec }
    }

    private static func splitCommaLimit(_ str: String, maxFields: Int) -> [String] {
        var result: [String] = []
        var currentStart = str.startIndex
        var idx = str.startIndex
        while idx < str.endIndex && result.count < maxFields - 1 {
            if str[idx] == "," {
                result.append(String(str[currentStart..<idx]).trimmingCharacters(in: .whitespaces))
                currentStart = str.index(after: idx)
            }
            idx = str.index(after: idx)
        }
        result.append(String(str[currentStart..<str.endIndex]).trimmingCharacters(in: .whitespaces))
        return result
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: ":").map(String.init)
        switch parts.count {
        case 3:
            guard let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]) else { return nil }
            return h * 3600 + m * 60 + s
        case 2:
            guard let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
            return m * 60 + s
        default:
            return nil
        }
    }

    private static func stripMarkupTags(_ str: String) -> String {
        var out = str.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        out = stripASSTags(out)
        return out
    }

    private static func stripASSTags(_ str: String) -> String {
        str.replacingOccurrences(of: "\\{[^\\}]+\\}", with: "", options: .regularExpression)
    }
}
