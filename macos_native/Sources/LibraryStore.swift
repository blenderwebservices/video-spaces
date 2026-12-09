import Cocoa

/// Central observable state store for the native macOS VideoSpaces application.
final class LibraryStore {
    let db = DatabaseService()
    let mediaProbe = MediaProbeService()

    var onChange: (() -> Void)?
    var onScanProgress: (() -> Void)?
    var onProbeDecisionRequired: ((_ locationName: String, _ locationId: Int64, _ estimate: ProbeEstimate) -> Void)?

    private(set) var locations: [ScannedLocation] = []
    private(set) var allVideos: [VideoItem] = []
    private var videoIndexById: [Int64: Int] = [:]
    private(set) var tags: [VideoTag] = []
    private(set) var folderTrees: [Int64: [FolderNode]] = [:]
    private(set) var settings: AppSettings = AppSettings()
    private(set) var scanProgress: ScanProgress = .idle
    private(set) var cacheSizeBytes: Int64 = 0

    // Navigation history (Back / Forward)
    private var navHistory: [NavigationEntry] = [NavigationEntry(section: .locations, locationId: nil, folderPath: nil)]
    private var navIndex: Int = 0

    var currentNav: NavigationEntry { navHistory[navIndex] }
    var activeSection: NavSection { currentNav.section }
    var selectedLocationId: Int64? { currentNav.locationId }
    var selectedFolderPath: String? { currentNav.folderPath }
    var canGoBack: Bool { navIndex > 0 }
    var canGoForward: Bool { navIndex < navHistory.count - 1 }

    var sidebarCollapsed: Bool = false
    var perspective: ViewPerspective = .grid
    var sortBy: VideoSortBy = .nameAsc
    var searchQuery: String = ""
    var filterTagId: Int64?
    var filterExtension: String?
    var filterResolution: String?

    // Multi-selection (checkbox mode) used to build the playback queue
    private(set) var selectionMode = false
    private(set) var selectedVideoIds = Set<Int64>()

    var palette: ThemePalette { settings.darkMode ? .dark : .light }

    private var cancelScanFlag = false
    private let scanQueue = DispatchQueue(label: "com.videospaces.scanner", qos: .userInitiated)
    private var connectivityTimer: Timer?

    func initialize() {
        settings = db.loadSettings()
        perspective = settings.defaultPerspective
        reloadFromDB()
        refreshConnectivity(notify: false)
        cacheSizeBytes = mediaProbe.getCacheSizeBytes()

        if let first = locations.first {
            navHistory = [NavigationEntry(section: .locations, locationId: first.id, folderPath: first.rootPath)]
            navIndex = 0
        }
        notify()

        connectivityTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            self?.refreshConnectivity(notify: true)
        }
    }

    func notify() {
        if Thread.isMainThread {
            onChange?()
        } else {
            DispatchQueue.main.async { [weak self] in self?.onChange?() }
        }
    }

    func notifyScanProgress() {
        if Thread.isMainThread {
            onScanProgress?()
        } else {
            DispatchQueue.main.async { [weak self] in self?.onScanProgress?() }
        }
    }

    private func reloadFromDB() {
        let prevConn = Dictionary(uniqueKeysWithValues: locations.map { ($0.id, $0.isConnected) })
        locations = db.getLocations().map { loc in
            var copy = loc
            copy.isConnected = prevConn[loc.id] ?? true
            return copy
        }
        allVideos = db.getAllVideos()
        videoIndexById = Dictionary(uniqueKeysWithValues: allVideos.enumerated().map { ($1.id, $0) })
        tags = db.getTags()
        rebuildTrees()
    }

    private func rebuildTrees() {
        var next: [Int64: [FolderNode]] = [:]
        for loc in locations {
            next[loc.id] = FolderTreeBuilder.build(for: loc, videos: allVideos)
        }
        folderTrees = next
    }

    func refreshConnectivity(notify shouldNotify: Bool = true) {
        guard !locations.isEmpty else { return }
        let fm = FileManager.default
        var changed = false
        for i in locations.indices {
            var isDir: ObjCBool = false
            let connected = fm.fileExists(atPath: locations[i].rootPath, isDirectory: &isDir) && isDir.boolValue
            if connected != locations[i].isConnected {
                locations[i].isConnected = connected
                changed = true
            }
        }
        if changed && shouldNotify {
            notify()
        }
    }

    // MARK: - Computed Properties

    var totalLibraryVideos: Int {
        Set(allVideos.map { $0.filePath }).count
    }

    var totalLibraryBytes: Int64 {
        var seen = Set<String>()
        var total: Int64 = 0
        for v in allVideos where seen.insert(v.filePath).inserted {
            total += v.sizeBytes
        }
        return total
    }

    var selectedLocation: ScannedLocation? {
        guard let id = selectedLocationId else { return nil }
        return locations.first { $0.id == id }
    }

    var breadcrumbs: [(label: String, path: String)] {
        guard let loc = selectedLocation else { return [] }
        let root = (loc.rootPath as NSString).standardizingPath
        let cur = ((selectedFolderPath ?? root) as NSString).standardizingPath
        var crumbs: [(String, String)] = [(loc.name, root)]
        let prefix = root.hasSuffix("/") ? root : root + "/"
        if cur != root && cur.hasPrefix(prefix) {
            let rel = String(cur.dropFirst(prefix.count))
            var running = root
            for part in rel.split(separator: "/").map(String.init) {
                running = (running as NSString).appendingPathComponent(part)
                crumbs.append((part, running))
            }
        }
        return crumbs
    }

    var visibleVideos: [VideoItem] {
        var list = allVideos

        switch activeSection {
        case .locations:
            if let locId = selectedLocationId {
                list = list.filter { $0.locationId == locId }
                if let folder = selectedFolderPath {
                    let normFolder = (folder as NSString).standardizingPath
                    let prefix = normFolder.hasSuffix("/") ? normFolder : normFolder + "/"
                    if settings.includeSubfoldersInView {
                        list = list.filter {
                            let vf = ($0.folderPath as NSString).standardizingPath
                            return vf == normFolder || vf.hasPrefix(prefix)
                        }
                    } else {
                        list = list.filter { ($0.folderPath as NSString).standardizingPath == normFolder }
                    }
                }
            }
        case .tags:
            list = deduplicatedByPath(list)
            if let tid = filterTagId {
                list = list.filter { $0.tagIds.contains(tid) }
            }
            if let ext = filterExtension {
                list = list.filter { $0.fileExtension.lowercased() == ext.lowercased() }
            }
            if let res = filterResolution {
                list = list.filter { $0.resolutionBadge == res }
            }
        case .favorites:
            list = deduplicatedByPath(list.filter { $0.isFavorite })
        case .history:
            list = deduplicatedByPath(list.filter { $0.lastPlayedAtMs != nil })
                .sorted { ($0.lastPlayedAtMs ?? 0) > ($1.lastPlayedAtMs ?? 0) }
        case .settings:
            return []
        }

        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            let tokens = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            list = list.filter { v in
                let hay = "\(v.fileName) \(v.formatBadge) \(v.fileExtension) \(v.resolutionBadge) \(v.codec ?? "") \(v.formattedDuration) \(v.hasSubtitles ? "subtitulos cc sub" : "")".lowercased()
                return tokens.allSatisfy { hay.contains($0) }
            }
        }

        if activeSection != .history {
            sortVideos(&list)
        }
        return list
    }

    /// Returns all videos inside a specific folder/location ordered by the active sort mode.
    private func deduplicatedByPath(_ items: [VideoItem]) -> [VideoItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.filePath).inserted }
    }

    func orderedVideos(forLocationId locationId: Int64, folderPath: String) -> [VideoItem] {
        let normFolder = (folderPath as NSString).standardizingPath
        let prefix = normFolder.hasSuffix("/") ? normFolder : normFolder + "/"
        var list = allVideos.filter { v in
            guard v.locationId == locationId else { return false }
            let vf = (v.folderPath as NSString).standardizingPath
            if settings.includeSubfoldersInView {
                return vf == normFolder || vf.hasPrefix(prefix)
            }
            return vf == normFolder
        }
        sortVideos(&list)
        return list
    }

    private func sortVideos(_ list: inout [VideoItem]) {
        switch sortBy {
        case .nameAsc:
            list.sort { $0.fileName.localizedStandardCompare($1.fileName) == .orderedAscending }
        case .nameDesc:
            list.sort { $0.fileName.localizedStandardCompare($1.fileName) == .orderedDescending }
        case .dateDesc:
            list.sort { ($0.modifiedAtMs ?? 0) > ($1.modifiedAtMs ?? 0) }
        case .dateAsc:
            list.sort { ($0.modifiedAtMs ?? 0) < ($1.modifiedAtMs ?? 0) }
        case .sizeDesc:
            list.sort { $0.sizeBytes > $1.sizeBytes }
        case .sizeAsc:
            list.sort { $0.sizeBytes < $1.sizeBytes }
        case .durationDesc:
            list.sort { ($0.durationMs ?? 0) > ($1.durationMs ?? 0) }
        }
    }

    // MARK: - Selection & Playback Queue

    /// Selected videos that are currently visible, in the active sort order.
    var selectedVisibleVideos: [VideoItem] {
        guard !selectedVideoIds.isEmpty else { return [] }
        return visibleVideos.filter { selectedVideoIds.contains($0.id) }
    }

    /// Queue to play: the checked videos, or every visible video when none is checked.
    var playbackQueue: [VideoItem] {
        let selected = selectedVisibleVideos
        return selected.isEmpty ? visibleVideos : selected
    }

    var hasActiveSelection: Bool { !selectedVisibleVideos.isEmpty }

    func enterSelectionMode(selecting id: Int64?) {
        selectionMode = true
        if let id = id { selectedVideoIds.insert(id) }
        notify()
    }

    func toggleSelection(_ id: Int64) {
        selectionMode = true
        if selectedVideoIds.contains(id) {
            selectedVideoIds.remove(id)
        } else {
            selectedVideoIds.insert(id)
        }
        notify()
    }

    func setSelection(_ ids: Set<Int64>, selected: Bool) {
        selectionMode = true
        if selected {
            selectedVideoIds.formUnion(ids)
        } else {
            selectedVideoIds.subtract(ids)
        }
        notify()
    }

    func exitSelectionMode() {
        guard selectionMode || !selectedVideoIds.isEmpty else { return }
        selectionMode = false
        selectedVideoIds = []
        notify()
    }

    // MARK: - Navigation

    private func pushNav(_ entry: NavigationEntry) {
        guard entry != currentNav else { return }
        selectionMode = false
        selectedVideoIds = []
        if navIndex < navHistory.count - 1 {
            navHistory.removeSubrange((navIndex + 1)..<navHistory.count)
        }
        navHistory.append(entry)
        navIndex = navHistory.count - 1
        notify()
    }

    func selectSection(_ section: NavSection) {
        if section == .locations {
            let loc = selectedLocation ?? locations.first
            pushNav(NavigationEntry(section: .locations, locationId: loc?.id, folderPath: selectedFolderPath ?? loc?.rootPath))
        } else {
            pushNav(NavigationEntry(section: section, locationId: selectedLocationId, folderPath: selectedFolderPath))
        }
    }

    func selectLocation(_ loc: ScannedLocation) {
        pushNav(NavigationEntry(section: .locations, locationId: loc.id, folderPath: loc.rootPath))
    }

    func selectFolder(locationId: Int64, folderPath: String) {
        pushNav(NavigationEntry(section: .locations, locationId: locationId, folderPath: folderPath))
    }

    func goBack() {
        guard canGoBack else { return }
        navIndex -= 1
        notify()
    }

    func goForward() {
        guard canGoForward else { return }
        navIndex += 1
        notify()
    }

    func toggleSidebar() {
        sidebarCollapsed.toggle()
        notify()
    }

    func setPerspective(_ p: ViewPerspective) {
        guard perspective != p else { return }
        perspective = p
        notify()
    }

    func setSortBy(_ s: VideoSortBy) {
        guard sortBy != s else { return }
        sortBy = s
        notify()
    }

    func setSearchQuery(_ q: String) {
        guard searchQuery != q else { return }
        searchQuery = q
        notify()
    }

    func toggleTagFilter(_ id: Int64) {
        filterTagId = (filterTagId == id) ? nil : id
        notify()
    }

    func toggleExtensionFilter(_ ext: String) {
        filterExtension = (filterExtension == ext) ? nil : ext
        notify()
    }

    func toggleResolutionFilter(_ res: String) {
        filterResolution = (filterResolution == res) ? nil : res
        notify()
    }

    func clearFilters() {
        filterTagId = nil
        filterExtension = nil
        filterResolution = nil
        notify()
    }

    // MARK: - Scanning

    func pickAndScanFolder(window: NSWindow?) {
        guard !scanProgress.isScanning else { return }
        let panel = NSOpenPanel()
        panel.title = "Seleccionar carpeta para escanear"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        let handleURL: (URL?) -> Void = { [weak self] url in
            guard let path = url?.path else { return }
            self?.scanFolder(path: path)
        }

        if let win = window {
            panel.beginSheetModal(for: win) { resp in
                if resp == .OK { handleURL(panel.url) }
            }
        } else if panel.runModal() == .OK {
            handleURL(panel.url)
        }
    }

    func scanFolder(path: String, customName: String? = nil) {
        guard !scanProgress.isScanning else { return }
        let normPath = (path as NSString).standardizingPath
        let displayName = customName ?? ((normPath as NSString).lastPathComponent.isEmpty ? normPath : (normPath as NSString).lastPathComponent)

        cancelScanFlag = false
        scanProgress = ScanProgress(
            isScanning: true,
            locationName: displayName,
            phaseLabel: "Escaneando archivos de video..."
        )
        notify()

        let hoverEnabled = settings.hoverScrubbingEnabled

        scanQueue.async { [weak self] in
            guard let self = self else { return }
            let loc = self.db.upsertLocation(name: displayName, rootPath: normPath)
            var lastDiscoveryNotify = CFAbsoluteTimeGetCurrent()
            let discovered = VideoScanner.scanDirectory(
                locationId: loc.id,
                rootPath: normPath,
                isCancelled: { self.cancelScanFlag },
                onProgress: { count, fileName in
                    let now = CFAbsoluteTimeGetCurrent()
                    guard count == 1 || fileName.isEmpty || (now - lastDiscoveryNotify) >= 0.2 else { return }
                    lastDiscoveryNotify = now
                    DispatchQueue.main.async {
                        self.scanProgress.discoveredVideos = count
                        self.scanProgress.currentFileName = fileName
                        self.notifyScanProgress()
                    }
                }
            )

            if self.cancelScanFlag {
                DispatchQueue.main.async {
                    self.reloadFromDB()
                    self.refreshConnectivity(notify: false)
                    self.scanProgress = .idle
                    self.cancelScanFlag = false
                    self.notify()
                }
                return
            }

            let synced = self.db.syncLocationVideos(locationId: loc.id, discovered: discovered)
            self.db.updateLocationLastScanned(locationId: loc.id)

            DispatchQueue.main.async {
                self.reloadFromDB()
                self.refreshConnectivity(notify: false)
                if let refreshed = self.locations.first(where: { $0.id == loc.id }) {
                    self.selectLocation(refreshed)
                }
            }

            let toProbe = synced.filter { $0.needsProbe }
            if !toProbe.isEmpty && !self.cancelScanFlag {
                let estimate = self.mediaProbe.estimateProbe(count: toProbe.count, hoverEnabled: hoverEnabled)
                if estimate.isHeavy {
                    let newCacheSize = self.mediaProbe.getCacheSizeBytes()
                    DispatchQueue.main.async {
                        self.cacheSizeBytes = newCacheSize
                        self.scanProgress = .idle
                        self.cancelScanFlag = false
                        self.notify()
                        self.onProbeDecisionRequired?(displayName, loc.id, estimate)
                    }
                    return
                }
                self.runProbeLoop(toProbe, label: displayName, hoverEnabled: hoverEnabled)
            }

            let newCacheSize = self.mediaProbe.getCacheSizeBytes()
            DispatchQueue.main.async {
                self.cacheSizeBytes = newCacheSize
                self.scanProgress = .idle
                self.cancelScanFlag = false
                self.notify()
            }
        }
    }

    func probeLocationPendingVideos(locationId: Int64, locationName: String) {
        guard !scanProgress.isScanning else { return }
        let targets = allVideos.filter { $0.locationId == locationId && $0.needsProbe }
        guard !targets.isEmpty else { return }
        startBackgroundProbe(targets, label: locationName)
    }

    func unprobedVideosInVisibleView() -> [VideoItem] {
        visibleVideos.filter { $0.needsProbe }
    }

    func probeVideo(_ video: VideoItem) {
        guard !scanProgress.isScanning else { return }
        startBackgroundProbe([video], label: video.fileName)
    }

    func probeCurrentFolder(includeAlreadyProbedIfAllDone: Bool = false) {
        guard !scanProgress.isScanning else { return }
        let unprobed = unprobedVideosInVisibleView()
        let targets = unprobed.isEmpty && includeAlreadyProbedIfAllDone ? visibleVideos : unprobed
        guard !targets.isEmpty else { return }
        let label = selectedFolderPath.map { ($0 as NSString).lastPathComponent } ?? selectedLocation?.name ?? "Carpeta actual"
        startBackgroundProbe(targets, label: label)
    }

    func probeFolderRecursively(locationId: Int64, folderPath: String, label: String, includeAlreadyProbedIfAllDone: Bool = true) {
        guard !scanProgress.isScanning else { return }
        let normFolder = (folderPath as NSString).standardizingPath
        let prefix = normFolder.hasSuffix("/") ? normFolder : normFolder + "/"
        let matching = allVideos.filter { v in
            guard v.locationId == locationId else { return false }
            let vf = (v.folderPath as NSString).standardizingPath
            return vf == normFolder || vf.hasPrefix(prefix)
        }
        let unprobed = matching.filter { $0.needsProbe }
        let targets = unprobed.isEmpty && includeAlreadyProbedIfAllDone ? matching : unprobed
        guard !targets.isEmpty else { return }
        startBackgroundProbe(targets, label: label)
    }

    private func startBackgroundProbe(_ targets: [VideoItem], label: String) {
        cancelScanFlag = false
        let hoverEnabled = settings.hoverScrubbingEnabled
        scanProgress = ScanProgress(
            isScanning: true,
            locationName: label,
            phaseLabel: "Generando miniaturas y metadatos...",
            discoveredVideos: targets.count,
            processedVideos: 0
        )
        notifyScanProgress()
        notify()

        scanQueue.async { [weak self] in
            guard let self = self else { return }
            self.runProbeLoop(targets, label: label, hoverEnabled: hoverEnabled)
            let newCacheSize = self.mediaProbe.getCacheSizeBytes()
            DispatchQueue.main.async {
                self.cacheSizeBytes = newCacheSize
                self.scanProgress = .idle
                self.cancelScanFlag = false
                self.notify()
            }
        }
    }

    private func runProbeLoop(_ toProbe: [VideoItem], label: String, hoverEnabled: Bool) {
        DispatchQueue.main.async {
            self.scanProgress = ScanProgress(
                isScanning: true,
                locationName: label,
                phaseLabel: "Generando miniaturas y metadatos...",
                discoveredVideos: toProbe.count,
                processedVideos: 0
            )
            self.notifyScanProgress()
        }

        var lastProgressNotify = CFAbsoluteTimeGetCurrent()
        var lastGridNotify = CFAbsoluteTimeGetCurrent()
        var pendingGridUpdates = false

        for (idx, video) in toProbe.enumerated() {
            if self.cancelScanFlag { break }

            autoreleasepool {
                let now = CFAbsoluteTimeGetCurrent()
                if idx == 0 || (now - lastProgressNotify) >= 0.2 {
                    lastProgressNotify = now
                    DispatchQueue.main.async {
                        self.scanProgress.processedVideos = idx
                        self.scanProgress.currentFileName = video.fileName
                        self.notifyScanProgress()
                    }
                }

                let res = self.mediaProbe.probeVideo(video, generateHoverPreviews: hoverEnabled)
                let detectedSubs = SubtitleService.findSubtitles(forVideoPath: video.filePath)
                let subsChanged = detectedSubs != video.subtitlePaths
                let hasMetadata = res.durationMs != nil || res.thumbnailPath != nil || res.width != nil || subsChanged
                if hasMetadata {
                    self.db.updateVideoMetadata(
                        videoId: video.id,
                        durationMs: res.durationMs,
                        width: res.width,
                        height: res.height,
                        codec: res.codec,
                        thumbnailPath: res.thumbnailPath,
                        previewPaths: res.previewPaths,
                        subtitlePaths: detectedSubs
                    )
                }

                let isLast = (idx == toProbe.count - 1)
                let afterNow = CFAbsoluteTimeGetCurrent()
                if hasMetadata { pendingGridUpdates = true }
                let shouldNotifyGrid = pendingGridUpdates && (isLast || (afterNow - lastGridNotify) >= 0.6)
                if shouldNotifyGrid {
                    lastGridNotify = afterNow
                    pendingGridUpdates = false
                }
                let shouldNotifyProg = isLast || (afterNow - lastProgressNotify) >= 0.2
                if shouldNotifyProg {
                    lastProgressNotify = afterNow
                }

                if hasMetadata || shouldNotifyProg || shouldNotifyGrid {
                    DispatchQueue.main.async {
                        if hasMetadata, let i = self.videoIndexById[video.id], i < self.allVideos.count, self.allVideos[i].id == video.id {
                            if let d = res.durationMs { self.allVideos[i].durationMs = d }
                            if let w = res.width { self.allVideos[i].width = w }
                            if let h = res.height { self.allVideos[i].height = h }
                            if let c = res.codec { self.allVideos[i].codec = c }
                            if let t = res.thumbnailPath { self.allVideos[i].thumbnailPath = t }
                            if !res.previewPaths.isEmpty { self.allVideos[i].previewPaths = res.previewPaths }
                            self.allVideos[i].subtitlePaths = detectedSubs
                        }
                        if shouldNotifyProg {
                            self.scanProgress.processedVideos = idx + 1
                            self.scanProgress.currentFileName = video.fileName
                            self.notifyScanProgress()
                        }
                        if shouldNotifyGrid {
                            self.notify()
                        }
                    }
                }
            }
        }
    }

    func cancelScan() {
        guard scanProgress.isScanning else { return }
        cancelScanFlag = true
        scanProgress.isCancelling = true
        scanProgress.phaseLabel = "Cancelando escaneo..."
        notify()
    }

    func removeLocation(_ loc: ScannedLocation) {
        db.deleteLocation(locationId: loc.id)
        reloadFromDB()
        if selectedLocationId == loc.id {
            let fallback = locations.first
            pushNav(NavigationEntry(section: .locations, locationId: fallback?.id, folderPath: fallback?.rootPath))
        } else {
            notify()
        }
    }

    // MARK: - Actions

    func toggleFavorite(_ video: VideoItem) {
        let next = !video.isFavorite
        db.setFavorite(videoId: video.id, isFavorite: next)
        var changed = false
        for i in allVideos.indices where allVideos[i].filePath == video.filePath {
            allVideos[i].isFavorite = next
            changed = true
        }
        if changed { notify() }
    }

    func recordPlayed(_ video: VideoItem) {
        db.recordPlayed(videoId: video.id)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var changed = false
        for i in allVideos.indices where allVideos[i].filePath == video.filePath {
            allVideos[i].lastPlayedAtMs = nowMs
            allVideos[i].playCount += 1
            changed = true
        }
        if changed { notify() }
    }

    func clearHistory() {
        db.clearHistory()
        for i in allVideos.indices {
            allVideos[i].lastPlayedAtMs = nil
            allVideos[i].playCount = 0
        }
        notify()
    }

    func createTag(name: String, colorHex: UInt32) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = db.createTag(name: trimmed, colorHex: colorHex)
        tags = db.getTags()
        notify()
    }

    func deleteTag(_ tag: VideoTag) {
        db.deleteTag(tagId: tag.id)
        if filterTagId == tag.id { filterTagId = nil }
        reloadFromDB()
        notify()
    }

    func updateVideoTags(_ video: VideoItem, tagIds: [Int64]) {
        db.setVideoTags(videoId: video.id, tagIds: tagIds)
        if let idx = allVideos.firstIndex(where: { $0.id == video.id }) {
            allVideos[idx].tagIds = tagIds
            notify()
        }
    }

    func updateSettings(_ next: AppSettings) {
        settings = next
        db.saveSettings(next)
        notify()
    }

    func toggleTheme() {
        var next = settings
        next.darkMode.toggle()
        updateSettings(next)
    }

    func clearThumbnailCache() {
        mediaProbe.clearCache()
        db.clearThumbnailReferences()
        reloadFromDB()
        cacheSizeBytes = mediaProbe.getCacheSizeBytes()
        notify()
    }
}
