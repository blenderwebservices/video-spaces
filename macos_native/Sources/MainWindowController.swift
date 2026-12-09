import Cocoa

/// Main TagSpaces-inspired two-panel desktop window for VideoSpaces Explorer.
final class MainWindowController: NSWindowController, NSSearchFieldDelegate, NSWindowDelegate {
    private let store: LibraryStore
    private let sidebar: SidebarView

    private let rootView = NSView()
    private let rightPane = LayoutAwarePane()
    private let topBar = NSView()
    private let topBarBorder = NSView()
    private let bannerContainer = NSView()
    private let filtersContainer = NSView()
    private let contentScroll = NSScrollView()
    private let contentHost = FlippedContentCanvas()
    private let perspectiveBar = NSView()

    private let sidebarToggleBtn = NSButton()
    private let backBtn = NSButton()
    private let forwardBtn = NSButton()
    private let breadcrumbsStack = NSStackView()
    private let playFolderBtn = NSButton()
    private let queueInfoBox = NSView()
    private let queueInfoLabel = NSTextField(labelWithString: "")
    private var keyMonitor: Any?
    private var lastScrollKey = ""
    private let searchField = NSSearchField()
    private let sortPopup = NSPopUpButton()

    private var sidebarWidthConstraint: NSLayoutConstraint!
    private var bannerHeightConstraint: NSLayoutConstraint!
    private var filtersHeightConstraint: NSLayoutConstraint!
    private var lastRenderedWidth: CGFloat = 0
    /// Only one player at a time: opening a new video closes (and stops) the previous one.
    private var currentPlayer: VideoPlayerWindowController?

    private enum VirtualLayout {
        case none
        case grid(videos: [VideoItem], width: CGFloat, immersive: Bool, palette: ThemePalette, cols: Int, cardW: CGFloat, cardH: CGFloat, pad: CGFloat, gap: CGFloat)
        case list(videos: [VideoItem], width: CGFloat, palette: ThemePalette)
    }
    private var virtualLayout: VirtualLayout = .none
    private var mountedItemViews: [Int: NSView] = [:]
    private var boundsObserver: NSObjectProtocol?

    init(store: LibraryStore) {
        self.store = store
        self.sidebar = SidebarView(store: store)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1320, height: 840),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "VideoSpaces Explorer \(AppConstants.appVersion)"
        win.minSize = NSSize(width: 1080, height: 600)
        win.center()

        super.init(window: win)
        win.delegate = self
        sidebar.hostWindow = win
        sidebar.onShowProperties = { [weak self] loc in
            self?.showLocationProperties(loc)
        }
        sidebar.onPlayFolder = { [weak self] locId, folderPath, _ in
            self?.playOrderedFolder(locationId: locId, folderPath: folderPath)
        }

        setupLayout()
        store.onChange = { [weak self] in
            guard let self = self else { return }
            // Only jump back to the top when the visible list itself changed
            // (folder, section, view, sort, search, filters), not on selection/thumbnail updates.
            let key = "\(self.store.activeSection.rawValue)|\(self.store.selectedLocationId ?? -1)|\(self.store.selectedFolderPath ?? "")|\(self.store.perspective.rawValue)|\(self.store.sortBy.rawValue)|\(self.store.searchQuery)|\(self.store.filterTagId ?? -1)|\(self.store.filterExtension ?? "")|\(self.store.filterResolution ?? "")"
            let changed = key != self.lastScrollKey
            self.lastScrollKey = key
            self.render(resetScroll: changed)
        }
        store.onScanProgress = { [weak self] in
            self?.sidebar.refreshStatusOnly()
        }
        store.onProbeDecisionRequired = { [weak self] name, locId, estimate in
            self?.showProbeDecisionAlert(locationName: name, locationId: locId, estimate: estimate)
        }
        // Esc leaves checkbox selection mode.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self,
                  event.keyCode == 53,
                  event.window === self.window,
                  self.store.selectionMode || !self.store.selectedVideoIds.isEmpty else { return event }
            self.store.exitSelectionMode()
            return nil
        }
        contentHost.onBackgroundClick = { [weak self] in
            self?.store.exitSelectionMode()
        }
        store.initialize()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let obs = boundsObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func focusSearch() {
        window?.makeFirstResponder(searchField)
    }

    func triggerScanFolder() {
        store.pickAndScanFolder(window: window)
    }

    // MARK: - Layout

    private func setupLayout() {
        guard let win = window else { return }
        rootView.wantsLayer = true
        win.contentView = rootView

        sidebar.translatesAutoresizingMaskIntoConstraints = false
        rightPane.wantsLayer = true
        rightPane.translatesAutoresizingMaskIntoConstraints = false
        rightPane.onLayout = { [weak self] in
            guard let self = self else { return }
            let w = self.contentScroll.bounds.width
            if w > 100 && abs(w - self.lastRenderedWidth) > 2 {
                self.renderContent(resetScroll: false)
            }
        }

        rootView.addSubview(sidebar)
        rootView.addSubview(rightPane)

        sidebarWidthConstraint = sidebar.widthAnchor.constraint(equalToConstant: 286)

        // Top Bar
        topBar.wantsLayer = true
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBarBorder.wantsLayer = true
        topBarBorder.translatesAutoresizingMaskIntoConstraints = false
        rightPane.addSubview(topBar)
        rightPane.addSubview(topBarBorder)

        setupTopBarControls()

        // Collapsible banner & filter bars with EXPLICIT height constraints so
        // contentScroll always fills 100% of remaining height!
        bannerContainer.translatesAutoresizingMaskIntoConstraints = false
        filtersContainer.translatesAutoresizingMaskIntoConstraints = false
        bannerHeightConstraint = bannerContainer.heightAnchor.constraint(equalToConstant: 0)
        filtersHeightConstraint = filtersContainer.heightAnchor.constraint(equalToConstant: 0)
        rightPane.addSubview(bannerContainer)
        rightPane.addSubview(filtersContainer)

        contentScroll.drawsBackground = false
        contentScroll.hasVerticalScroller = true
        contentScroll.autohidesScrollers = true
        contentScroll.borderType = .noBorder
        contentScroll.documentView = contentHost
        contentScroll.contentView.postsBoundsChangedNotifications = true
        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: contentScroll.contentView,
            queue: .main
        ) { [weak self] _ in
            self?.updateVisibleItems()
        }
        contentScroll.translatesAutoresizingMaskIntoConstraints = false
        rightPane.addSubview(contentScroll)

        // Floating Bottom-Right Perspective Switcher
        perspectiveBar.wantsLayer = true
        perspectiveBar.layer?.cornerRadius = 12
        perspectiveBar.layer?.borderWidth = 1
        perspectiveBar.shadow = {
            let s = NSShadow()
            s.shadowBlurRadius = 14
            s.shadowOffset = NSSize(width: 0, height: -3)
            s.shadowColor = NSColor.black.withAlphaComponent(0.18)
            return s
        }()
        perspectiveBar.translatesAutoresizingMaskIntoConstraints = false
        rightPane.addSubview(perspectiveBar)

        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: rootView.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            sidebarWidthConstraint,

            rightPane.topAnchor.constraint(equalTo: rootView.topAnchor),
            rightPane.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            rightPane.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            rightPane.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),

            topBar.topAnchor.constraint(equalTo: rightPane.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: rightPane.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: rightPane.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 56),

            topBarBorder.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            topBarBorder.leadingAnchor.constraint(equalTo: rightPane.leadingAnchor),
            topBarBorder.trailingAnchor.constraint(equalTo: rightPane.trailingAnchor),
            topBarBorder.heightAnchor.constraint(equalToConstant: 1),

            bannerContainer.topAnchor.constraint(equalTo: topBarBorder.bottomAnchor),
            bannerContainer.leadingAnchor.constraint(equalTo: rightPane.leadingAnchor),
            bannerContainer.trailingAnchor.constraint(equalTo: rightPane.trailingAnchor),
            bannerHeightConstraint,

            filtersContainer.topAnchor.constraint(equalTo: bannerContainer.bottomAnchor),
            filtersContainer.leadingAnchor.constraint(equalTo: rightPane.leadingAnchor),
            filtersContainer.trailingAnchor.constraint(equalTo: rightPane.trailingAnchor),
            filtersHeightConstraint,

            contentScroll.topAnchor.constraint(equalTo: filtersContainer.bottomAnchor),
            contentScroll.leadingAnchor.constraint(equalTo: rightPane.leadingAnchor),
            contentScroll.trailingAnchor.constraint(equalTo: rightPane.trailingAnchor),
            contentScroll.bottomAnchor.constraint(equalTo: rightPane.bottomAnchor),

            perspectiveBar.trailingAnchor.constraint(equalTo: rightPane.trailingAnchor, constant: -20),
            perspectiveBar.bottomAnchor.constraint(equalTo: rightPane.bottomAnchor, constant: -20),
            perspectiveBar.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    private func setupTopBarControls() {
        sidebarToggleBtn.isBordered = false
        sidebarToggleBtn.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Barra lateral")
        sidebarToggleBtn.toolTip = "Mostrar/ocultar barra lateral"
        sidebarToggleBtn.target = self
        sidebarToggleBtn.action = #selector(toggleSidebarTapped)
        sidebarToggleBtn.translatesAutoresizingMaskIntoConstraints = false

        backBtn.isBordered = false
        backBtn.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Atrás")
        backBtn.toolTip = "Atrás"
        backBtn.target = self
        backBtn.action = #selector(goBackTapped)
        backBtn.translatesAutoresizingMaskIntoConstraints = false

        forwardBtn.isBordered = false
        forwardBtn.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Adelante")
        forwardBtn.toolTip = "Adelante"
        forwardBtn.target = self
        forwardBtn.action = #selector(goForwardTapped)
        forwardBtn.translatesAutoresizingMaskIntoConstraints = false

        breadcrumbsStack.orientation = .horizontal
        breadcrumbsStack.spacing = 4
        breadcrumbsStack.alignment = .centerY
        breadcrumbsStack.translatesAutoresizingMaskIntoConstraints = false

        playFolderBtn.isBordered = false
        playFolderBtn.wantsLayer = true
        playFolderBtn.layer?.cornerRadius = 8
        playFolderBtn.target = self
        playFolderBtn.action = #selector(playCurrentFolderTapped)
        playFolderBtn.translatesAutoresizingMaskIntoConstraints = false

        // Smart box: total playback time of the queue (selected videos, or all visible)
        queueInfoBox.wantsLayer = true
        queueInfoBox.layer?.cornerRadius = 8
        queueInfoBox.layer?.borderWidth = 1
        queueInfoBox.translatesAutoresizingMaskIntoConstraints = false
        queueInfoLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        queueInfoLabel.lineBreakMode = .byTruncatingTail
        queueInfoLabel.translatesAutoresizingMaskIntoConstraints = false
        queueInfoBox.addSubview(queueInfoLabel)
        NSLayoutConstraint.activate([
            queueInfoLabel.leadingAnchor.constraint(equalTo: queueInfoBox.leadingAnchor, constant: 9),
            queueInfoLabel.trailingAnchor.constraint(equalTo: queueInfoBox.trailingAnchor, constant: -9),
            queueInfoLabel.centerYAnchor.constraint(equalTo: queueInfoBox.centerYAnchor)
        ])
        breadcrumbsStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        searchField.placeholderString = "Buscar ⌘K (nombre, 4K, MP4...)"
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.translatesAutoresizingMaskIntoConstraints = false

        sortPopup.pullsDown = false
        sortPopup.font = .systemFont(ofSize: 12)
        sortPopup.addItems(withTitles: VideoSortBy.allCases.map { $0.label })
        sortPopup.target = self
        sortPopup.action = #selector(sortChanged(_:))
        sortPopup.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(sidebarToggleBtn)
        topBar.addSubview(backBtn)
        topBar.addSubview(forwardBtn)
        topBar.addSubview(breadcrumbsStack)
        topBar.addSubview(playFolderBtn)
        topBar.addSubview(queueInfoBox)
        topBar.addSubview(searchField)
        topBar.addSubview(sortPopup)

        NSLayoutConstraint.activate([
            sidebarToggleBtn.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            sidebarToggleBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            sidebarToggleBtn.widthAnchor.constraint(equalToConstant: 28),
            sidebarToggleBtn.heightAnchor.constraint(equalToConstant: 28),

            backBtn.leadingAnchor.constraint(equalTo: sidebarToggleBtn.trailingAnchor, constant: 4),
            backBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            backBtn.widthAnchor.constraint(equalToConstant: 24),
            backBtn.heightAnchor.constraint(equalToConstant: 24),

            forwardBtn.leadingAnchor.constraint(equalTo: backBtn.trailingAnchor, constant: 2),
            forwardBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            forwardBtn.widthAnchor.constraint(equalToConstant: 24),
            forwardBtn.heightAnchor.constraint(equalToConstant: 24),

            breadcrumbsStack.leadingAnchor.constraint(equalTo: forwardBtn.trailingAnchor, constant: 10),
            breadcrumbsStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            breadcrumbsStack.trailingAnchor.constraint(lessThanOrEqualTo: playFolderBtn.leadingAnchor, constant: -10),

            sortPopup.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),
            sortPopup.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            sortPopup.widthAnchor.constraint(equalToConstant: 150),

            searchField.trailingAnchor.constraint(equalTo: sortPopup.leadingAnchor, constant: -10),
            searchField.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            searchField.widthAnchor.constraint(equalToConstant: 190),

            queueInfoBox.trailingAnchor.constraint(equalTo: searchField.leadingAnchor, constant: -10),
            queueInfoBox.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            queueInfoBox.heightAnchor.constraint(equalToConstant: 30),

            playFolderBtn.trailingAnchor.constraint(equalTo: queueInfoBox.leadingAnchor, constant: -6),
            playFolderBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            playFolderBtn.heightAnchor.constraint(equalToConstant: 30)
        ])
    }

    func windowDidResize(_ notification: Notification) {
        renderContent(resetScroll: false)
    }

    // MARK: - Full Render

    private func render(resetScroll: Bool) {
        let p = store.palette
        window?.appearance = NSAppearance(named: p.isDark ? .darkAqua : .aqua)
        rootView.layer?.backgroundColor = p.canvasBg.cgColor
        rightPane.layer?.backgroundColor = p.canvasBg.cgColor
        topBar.layer?.backgroundColor = p.canvasBg.cgColor
        topBarBorder.layer?.backgroundColor = p.border.cgColor

        sidebarWidthConstraint.constant = store.sidebarCollapsed ? 0 : 286
        sidebar.isHidden = store.sidebarCollapsed
        sidebar.refresh()

        // TopBar controls
        sidebarToggleBtn.contentTintColor = p.textSecondary
        backBtn.isEnabled = store.canGoBack
        backBtn.contentTintColor = store.canGoBack ? p.textPrimary : p.border
        forwardBtn.isEnabled = store.canGoForward
        forwardBtn.contentTintColor = store.canGoForward ? p.textPrimary : p.border

        let showSearch = store.activeSection != .settings
        searchField.isHidden = !showSearch
        sortPopup.isHidden = !showSearch || store.activeSection == .history

        if let sortIdx = VideoSortBy.allCases.firstIndex(of: store.sortBy) {
            sortPopup.selectItem(at: sortIdx)
        }

        let videos = store.visibleVideos
        let canPlayFolder = showSearch && !videos.isEmpty
        playFolderBtn.isHidden = !canPlayFolder
        queueInfoBox.isHidden = !canPlayFolder
        if canPlayFolder {
            let queue = store.playbackQueue
            let selectedCount = store.selectedVisibleVideos.count
            let totalMs = queue.reduce(Int64(0)) { $0 + ($1.durationMs ?? 0) }
            let unknown = queue.contains { $0.durationMs == nil }
            let timeText = AppFormatters.formatDuration(totalMs > 0 ? totalMs : nil) + (unknown && totalMs > 0 ? "+" : "")

            playFolderBtn.layer?.backgroundColor = p.accent.cgColor
            playFolderBtn.toolTip = selectedCount > 0
                ? "Reproducir los \(selectedCount) videos seleccionados (\(store.sortBy.label))"
                : "Reproducir los \(videos.count) videos en orden: \(store.sortBy.label)"
            playFolderBtn.attributedTitle = NSAttributedString(
                string: selectedCount > 0
                    ? "  ▶ Reproducir selección  "
                    : "  ▶ Reproducir cola (\(queue.count))  ",
                attributes: [
                    .foregroundColor: NSColor.white,
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold)
                ]
            )

            let hasSel = selectedCount > 0
            queueInfoBox.layer?.backgroundColor = hasSel ? p.accentSoft.cgColor : p.surfaceMuted.cgColor
            queueInfoBox.layer?.borderColor = hasSel ? p.accent.cgColor : p.border.cgColor
            queueInfoLabel.textColor = hasSel ? p.accent : p.textSecondary
            queueInfoLabel.stringValue = hasSel
                ? "✓ \(selectedCount) · \(timeText)"
                : "⏱ \(timeText)"
            queueInfoBox.toolTip = hasSel
                ? "\(selectedCount) seleccionados — duración total: \(timeText)"
                : "Sin selección: se reproduce toda la cola — duración total: \(timeText)"
        }

        rebuildBreadcrumbs(palette: p)
        rebuildBanner(palette: p)
        rebuildFiltersBar(palette: p)
        renderContent(resetScroll: resetScroll)
        rebuildPerspectiveSwitcher(palette: p)
    }

    private func rebuildBreadcrumbs(palette p: ThemePalette) {
        breadcrumbsStack.arrangedSubviews.forEach {
            breadcrumbsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        switch store.activeSection {
        case .locations:
            let crumbs = store.breadcrumbs
            if crumbs.isEmpty {
                let lbl = NSTextField(labelWithString: "Explorador de Videos")
                lbl.font = .systemFont(ofSize: 14, weight: .semibold)
                lbl.textColor = p.textPrimary
                breadcrumbsStack.addArrangedSubview(lbl)
                return
            }
            for (idx, crumb) in crumbs.enumerated() {
                if idx > 0 {
                    let sep = NSTextField(labelWithString: "›")
                    sep.font = .systemFont(ofSize: 14, weight: .regular)
                    sep.textColor = p.textSecondary
                    breadcrumbsStack.addArrangedSubview(sep)
                }
                let btn = BreadcrumbButton(title: crumb.label, path: crumb.path)
                btn.isBordered = false
                let isLast = idx == crumbs.count - 1
                btn.font = .systemFont(ofSize: 13.5, weight: isLast ? .semibold : .regular)
                btn.contentTintColor = isLast ? p.textPrimary : p.textSecondary
                btn.target = self
                btn.action = #selector(breadcrumbTapped(_:))
                breadcrumbsStack.addArrangedSubview(btn)
            }
        case .tags:
            addHeaderTitle("Etiquetas y Filtros", palette: p)
        case .favorites:
            addHeaderTitle("Videos Favoritos", palette: p)
        case .history:
            addHeaderTitle("Historial de Reproducción", palette: p)
        case .settings:
            addHeaderTitle("Preferencias", palette: p)
        }
    }

    private func addHeaderTitle(_ text: String, palette p: ThemePalette) {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = .systemFont(ofSize: 14.5, weight: .semibold)
        lbl.textColor = p.textPrimary
        breadcrumbsStack.addArrangedSubview(lbl)
    }

    private func rebuildBanner(palette p: ThemePalette) {
        bannerContainer.subviews.forEach { $0.removeFromSuperview() }
        if store.activeSection == .locations,
           let loc = store.selectedLocation,
           !loc.isConnected {
            showBannerBar(
                text: "⚠︎ \"\(loc.name)\" está desconectada. Conecta la unidad para reproducir o re-escanear tus videos.",
                buttonTitle: "Comprobar",
                action: #selector(checkConnectivityTapped),
                background: p.warning.withAlphaComponent(0.14),
                palette: p
            )
            return
        }

        if store.activeSection != .settings && !store.scanProgress.isScanning {
            let pendingCount = store.unprobedVideosInVisibleView().count
            if pendingCount > 0 {
                let est = store.mediaProbe.estimateProbe(count: pendingCount, hoverEnabled: store.settings.hoverScrubbingEnabled)
                let text = "🎞 \(pendingCount) videos sin miniatura ni duración en esta vista (aprox. \(AppFormatters.formatBytes(est.estimatedBytes)) · \(AppFormatters.formatEta(est.estimatedSeconds)))."
                showBannerBar(
                    text: text,
                    buttonTitle: "Generar para esta carpeta",
                    action: #selector(probeCurrentFolderTapped),
                    background: p.accentSoft.withAlphaComponent(p.isDark ? 0.45 : 0.7),
                    palette: p
                )
                return
            }
        }

        bannerHeightConstraint.constant = 0
    }

    private func showBannerBar(text: String, buttonTitle: String, action: Selector, background: NSColor, palette p: ThemePalette) {
        bannerHeightConstraint.constant = 40
        let bar = NSView()
        bar.wantsLayer = true
        bar.layer?.backgroundColor = background.cgColor
        bar.translatesAutoresizingMaskIntoConstraints = false
        bannerContainer.addSubview(bar)

        let msg = NSTextField(labelWithString: text)
        msg.font = .systemFont(ofSize: 12.5)
        msg.textColor = p.textPrimary
        msg.lineBreakMode = .byTruncatingTail
        msg.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        msg.translatesAutoresizingMaskIntoConstraints = false

        let btn = NSButton(title: buttonTitle, target: self, action: action)
        btn.bezelStyle = .rounded
        btn.font = .systemFont(ofSize: 11.5, weight: .semibold)
        btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.translatesAutoresizingMaskIntoConstraints = false

        bar.addSubview(msg)
        bar.addSubview(btn)

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: bannerContainer.topAnchor),
            bar.bottomAnchor.constraint(equalTo: bannerContainer.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: bannerContainer.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: bannerContainer.trailingAnchor),

            msg.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 18),
            msg.trailingAnchor.constraint(lessThanOrEqualTo: btn.leadingAnchor, constant: -12),
            msg.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            btn.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16),
            btn.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ])
    }

    private func rebuildFiltersBar(palette p: ThemePalette) {
        filtersContainer.subviews.forEach { $0.removeFromSuperview() }
        guard store.activeSection == .tags else {
            filtersHeightConstraint.constant = 0
            return
        }

        filtersHeightConstraint.constant = 80
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = p.surfaceMuted.cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        filtersContainer.addSubview(box)

        let vStack = NSStackView()
        vStack.orientation = .vertical
        vStack.alignment = .leading
        vStack.spacing = 8
        vStack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(vStack)

        // Row 1: Tags
        let tagRow = NSStackView()
        tagRow.orientation = .horizontal
        tagRow.spacing = 6
        let tagHeader = NSTextField(labelWithString: "ETIQUETAS:")
        tagHeader.font = .systemFont(ofSize: 10.5, weight: .bold)
        tagHeader.textColor = p.textSecondary
        tagRow.addArrangedSubview(tagHeader)

        for tag in store.tags {
            let active = store.filterTagId == tag.id
            let chip = makeFilterPill(
                title: "● \(tag.name)",
                selected: active,
                accentColor: NSColor(hex: tag.colorHex),
                palette: p
            ) { [weak self] in self?.store.toggleTagFilter(tag.id) }
            tagRow.addArrangedSubview(chip)
        }

        let addTagBtn = NSButton(title: "+ Nueva", target: self, action: #selector(createTagTapped))
        addTagBtn.bezelStyle = .rounded
        addTagBtn.font = .systemFont(ofSize: 11, weight: .medium)
        tagRow.addArrangedSubview(addTagBtn)
        vStack.addArrangedSubview(tagRow)

        // Row 2: Formats & Resolution
        let mediaRow = NSStackView()
        mediaRow.orientation = .horizontal
        mediaRow.spacing = 5
        let fmtLbl = NSTextField(labelWithString: "FORMATO:")
        fmtLbl.font = .systemFont(ofSize: 10.5, weight: .bold)
        fmtLbl.textColor = p.textSecondary
        mediaRow.addArrangedSubview(fmtLbl)

        for ext in ["mp4", "mkv", "mov", "avi", "webm"] {
            let fullExt = ".\(ext)"
            let chip = makeFilterPill(
                title: ext.uppercased(),
                selected: store.filterExtension == fullExt,
                accentColor: p.accent,
                palette: p
            ) { [weak self] in self?.store.toggleExtensionFilter(fullExt) }
            mediaRow.addArrangedSubview(chip)
        }

        let resLbl = NSTextField(labelWithString: "  CALIDAD:")
        resLbl.font = .systemFont(ofSize: 10.5, weight: .bold)
        resLbl.textColor = p.textSecondary
        mediaRow.addArrangedSubview(resLbl)

        for res in ["4K", "1080p", "720p"] {
            let chip = makeFilterPill(
                title: res,
                selected: store.filterResolution == res,
                accentColor: p.accent,
                palette: p
            ) { [weak self] in self?.store.toggleResolutionFilter(res) }
            mediaRow.addArrangedSubview(chip)
        }

        if store.filterTagId != nil || store.filterExtension != nil || store.filterResolution != nil {
            let clearBtn = NSButton(title: "Limpiar", target: self, action: #selector(clearFiltersTapped))
            clearBtn.isBordered = false
            clearBtn.contentTintColor = p.accent
            clearBtn.font = .systemFont(ofSize: 11.5, weight: .semibold)
            mediaRow.addArrangedSubview(clearBtn)
        }
        vStack.addArrangedSubview(mediaRow)

        let bottomLine = NSView()
        bottomLine.wantsLayer = true
        bottomLine.layer?.backgroundColor = p.border.cgColor
        bottomLine.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(bottomLine)

        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: filtersContainer.topAnchor),
            box.bottomAnchor.constraint(equalTo: filtersContainer.bottomAnchor),
            box.leadingAnchor.constraint(equalTo: filtersContainer.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: filtersContainer.trailingAnchor),

            vStack.topAnchor.constraint(equalTo: box.topAnchor, constant: 10),
            vStack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 18),
            vStack.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -18),

            bottomLine.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            bottomLine.heightAnchor.constraint(equalToConstant: 1)
        ])
    }

    private func makeFilterPill(
        title: String,
        selected: Bool,
        accentColor: NSColor,
        palette p: ThemePalette,
        action: @escaping () -> Void
    ) -> NSView {
        let pill = ClickableRowView()
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 11
        pill.layer?.backgroundColor = selected ? accentColor.withAlphaComponent(0.2).cgColor : p.canvasBg.cgColor
        pill.layer?.borderWidth = 1
        pill.layer?.borderColor = selected ? accentColor.cgColor : p.border.cgColor
        pill.onClick = action
        pill.translatesAutoresizingMaskIntoConstraints = false

        let lbl = NSTextField(labelWithString: title)
        lbl.font = .systemFont(ofSize: 11.5, weight: selected ? .semibold : .regular)
        lbl.textColor = selected ? accentColor : p.textPrimary
        lbl.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.topAnchor.constraint(equalTo: pill.topAnchor, constant: 4),
            lbl.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -4),
            lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
            lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9)
        ])
        return pill
    }

    // MARK: - Main Content Area

    private func renderContent(resetScroll: Bool) {
        let p = store.palette
        mountedItemViews.removeAll()
        virtualLayout = .none
        contentHost.subviews.forEach { $0.removeFromSuperview() }

        let availableWidth = max(540, contentScroll.bounds.width > 100 ? contentScroll.bounds.width : 1030)
        lastRenderedWidth = availableWidth

        if store.activeSection == .settings {
            perspectiveBar.isHidden = true
            buildSettingsView(width: availableWidth, palette: p)
            if resetScroll { scrollToTop() }
            return
        }

        let videos = store.visibleVideos
        perspectiveBar.isHidden = videos.isEmpty

        if videos.isEmpty {
            buildEmptyState(width: availableWidth, palette: p)
            if resetScroll { scrollToTop() }
            return
        }

        switch store.perspective {
        case .grid:
            buildGrid(videos: videos, width: availableWidth, immersive: false, palette: p)
        case .gallery:
            buildGrid(videos: videos, width: availableWidth, immersive: true, palette: p)
        case .list:
            buildDetailedList(videos: videos, width: availableWidth, palette: p)
        }

        if resetScroll {
            scrollToTop()
        }
        updateVisibleItems()
    }

    private func scrollToTop() {
        contentScroll.contentView.scroll(to: .zero)
        contentScroll.reflectScrolledClipView(contentScroll.contentView)
    }

    private func buildGrid(videos: [VideoItem], width: CGFloat, immersive: Bool, palette p: ThemePalette) {
        let pad: CGFloat = immersive ? 6 : 18
        let gap: CGFloat = immersive ? 6 : 16
        let minCardW: CGFloat = immersive ? 290 : 230
        let cols = max(1, Int((width - pad * 2 + gap) / (minCardW + gap)))
        let cardW = floor((width - pad * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols))
        let cardH = immersive ? floor(cardW * 9.0 / 16.0) : floor(cardW * 9.0 / 16.0 + 48)

        let totalRows = (videos.count + cols - 1) / cols
        let totalH = pad + CGFloat(totalRows) * (cardH + gap) + 84
        contentHost.frame = NSRect(x: 0, y: 0, width: width, height: max(contentScroll.bounds.height, totalH))
        virtualLayout = .grid(
            videos: videos,
            width: width,
            immersive: immersive,
            palette: p,
            cols: cols,
            cardW: cardW,
            cardH: cardH,
            pad: pad,
            gap: gap
        )
    }

    private func buildDetailedList(videos: [VideoItem], width: CGFloat, palette p: ThemePalette) {
        // Header Row (flipped)
        let header = FlippedRowBox(frame: NSRect(x: 0, y: 0, width: width, height: 36))
        header.wantsLayer = true
        header.layer?.backgroundColor = p.surfaceMuted.cgColor
        let cols: [(String, CGFloat, CGFloat)] = [
            ("NOMBRE", 48, max(120, width - 580)),
            ("TAMAÑO", width - 520, 85),
            ("CÓDEC", width - 430, 80),
            ("RESOLUCIÓN", width - 345, 95),
            ("MODIFICADO", width - 245, 105),
            ("DURACIÓN", width - 135, 65)
        ]
        for (title, x, w) in cols {
            let lbl = NSTextField(labelWithString: title)
            lbl.frame = NSRect(x: x, y: 10, width: w, height: 16)
            lbl.font = .systemFont(ofSize: 10.5, weight: .bold)
            lbl.textColor = p.textSecondary
            header.addSubview(lbl)
        }
        let hLine = NSView(frame: NSRect(x: 0, y: 35, width: width, height: 1))
        hLine.wantsLayer = true
        hLine.layer?.backgroundColor = p.border.cgColor
        header.addSubview(hLine)

        // Header checkbox: checks / unchecks every video in the list
        let visibleIds = Set(videos.map { $0.id })
        let selectedCount = visibleIds.intersection(store.selectedVideoIds).count
        let headerCheck = ActionButton(frame: NSRect(x: 18, y: 9, width: 20, height: 18)) { [weak self] in
            guard let self = self else { return }
            let allSelected = !visibleIds.isEmpty && visibleIds.isSubset(of: self.store.selectedVideoIds)
            self.store.setSelection(visibleIds, selected: !allSelected)
        }
        headerCheck.setButtonType(.switch)
        headerCheck.title = ""
        headerCheck.allowsMixedState = true
        headerCheck.state = selectedCount == 0 ? .off : (selectedCount == visibleIds.count ? .on : .mixed)
        headerCheck.toolTip = "Seleccionar / quitar todos (solo los marcados entran a la cola)"
        header.addSubview(headerCheck)
        contentHost.addSubview(header)

        let totalH = 36 + CGFloat(videos.count) * 50 + 84
        contentHost.frame = NSRect(x: 0, y: 0, width: width, height: max(contentScroll.bounds.height, totalH))
        virtualLayout = .list(videos: videos, width: width, palette: p)
    }

    private func updateVisibleItems() {
        let visibleRect: NSRect
        if contentScroll.bounds.height > 0 {
            visibleRect = contentScroll.documentVisibleRect
        } else {
            visibleRect = NSRect(x: 0, y: 0, width: max(540, lastRenderedWidth), height: 900)
        }
        let buffer: CGFloat = 350
        let visMinY = max(0, visibleRect.minY - buffer)
        let visMaxY = visibleRect.maxY + buffer

        switch virtualLayout {
        case .none:
            return

        case let .grid(videos, _, immersive, p, cols, cardW, cardH, pad, gap):
            guard !videos.isEmpty else { return }
            let rowStride = max(1, cardH + gap)
            let firstRow = max(0, Int(floor((visMinY - pad) / rowStride)))
            let lastRow = max(firstRow, Int(floor((visMaxY - pad) / rowStride)))
            let startIdx = min(videos.count, firstRow * cols)
            let endIdx = min(videos.count, (lastRow + 1) * cols)
            let needed = startIdx..<endIdx

            for (idx, view) in mountedItemViews where !needed.contains(idx) {
                view.removeFromSuperview()
                mountedItemViews.removeValue(forKey: idx)
            }

            for index in needed where mountedItemViews[index] == nil {
                let video = videos[index]
                let row = index / cols
                let col = index % cols
                let x = pad + CGFloat(col) * (cardW + gap)
                let y = pad + CGFloat(row) * (cardH + gap)

                let card = VideoCardView(
                    video: video,
                    palette: p,
                    hoverScrubbingEnabled: store.settings.hoverScrubbingEnabled,
                    immersiveGallery: immersive,
                    selectionMode: store.selectionMode,
                    isSelected: store.selectedVideoIds.contains(video.id)
                )
                card.frame = NSRect(x: x, y: y, width: cardW, height: cardH)
                card.onLongPress = { [weak self] in self?.store.enterSelectionMode(selecting: video.id) }
                card.onToggleSelect = { [weak self] in self?.store.toggleSelection(video.id) }
                card.onOpen = { [weak self] in self?.openVideo(at: index, in: videos) }
                card.onOpenNative = { [weak self] in self?.openVideoNative(video) }
                card.onToggleFavorite = { [weak self] in self?.store.toggleFavorite(video) }
                card.onEditTags = { [weak self] in self?.showVideoTagsDialog(video) }
                card.onProbeVideo = { [weak self] in self?.store.probeVideo(video) }
                card.onProbeFolder = { [weak self] in self?.store.probeCurrentFolder(includeAlreadyProbedIfAllDone: true) }
                card.onRevealInFinder = { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: video.filePath)]) }
                contentHost.addSubview(card)
                mountedItemViews[index] = card
            }

        case let .list(videos, width, p):
            guard !videos.isEmpty else { return }
            let firstRow = max(0, Int(floor((visMinY - 36) / 50.0)))
            let lastRow = max(firstRow, Int(floor((visMaxY - 36) / 50.0)))
            let startIdx = min(videos.count, firstRow)
            let endIdx = min(videos.count, lastRow + 1)
            let needed = startIdx..<endIdx

            for (idx, view) in mountedItemViews where !needed.contains(idx) {
                view.removeFromSuperview()
                mountedItemViews.removeValue(forKey: idx)
            }

            for index in needed where mountedItemViews[index] == nil {
                let row = makeDetailedListRow(index: index, video: videos[index], videos: videos, width: width, palette: p)
                contentHost.addSubview(row)
                mountedItemViews[index] = row
            }
        }
    }

    private func makeDetailedListRow(index: Int, video: VideoItem, videos: [VideoItem], width: CGFloat, palette p: ThemePalette) -> DetailedListRowView {
        let y = 36 + CGFloat(index) * 50
        let isRowSelected = store.selectedVideoIds.contains(video.id)
        let row = DetailedListRowView(
            frame: NSRect(x: 0, y: y, width: width, height: 50),
            hoverBg: p.surfaceMuted
        )
        if isRowSelected {
            row.restingBg = p.accentSoft.withAlphaComponent(0.7)
        }
        row.onDoubleClick = { [weak self] in self?.openVideo(at: index, in: videos) }

        let rowCheck = ActionButton(frame: NSRect(x: 18, y: 16, width: 20, height: 18)) { [weak self] in
            self?.store.toggleSelection(video.id)
        }
        rowCheck.setButtonType(.switch)
        rowCheck.title = ""
        rowCheck.state = isRowSelected ? .on : .off
        row.addSubview(rowCheck)

        let thumb = NSImageView(frame: NSRect(x: 48, y: 8, width: 60, height: 34))
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 5
        thumb.layer?.masksToBounds = true
        thumb.layer?.backgroundColor = p.sidebarBg.cgColor
        thumb.imageScaling = .scaleProportionallyUpOrDown
        if let tp = video.thumbnailPath, let img = VideoCardView.cachedImage(at: tp) {
            thumb.image = img
        } else {
            thumb.image = NSImage(systemSymbolName: "film", accessibilityDescription: nil)
            thumb.contentTintColor = p.textSecondary
        }
        row.addSubview(thumb)

        let nameLbl = NSTextField(labelWithString: video.fileName)
        nameLbl.frame = NSRect(x: 118, y: 8, width: max(120, width - 650), height: 17)
        nameLbl.font = .systemFont(ofSize: 13, weight: .medium)
        nameLbl.textColor = p.textPrimary
        nameLbl.lineBreakMode = .byTruncatingTail
        row.addSubview(nameLbl)

        let badgeParts = [video.formatBadge, video.resolutionBadge, video.hasSubtitles ? "CC" : ""]
            .filter { !$0.isEmpty }
            .joined(separator: " • ")
        let fmtLbl = NSTextField(labelWithString: badgeParts)
        fmtLbl.frame = NSRect(x: 118, y: 27, width: 120, height: 14)
        fmtLbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        fmtLbl.textColor = p.accent
        row.addSubview(fmtLbl)

        let cellValues: [(String, CGFloat, CGFloat, NSColor, NSFont.Weight)] = [
            (video.formattedSize, width - 520, 85, p.textSecondary, .regular),
            (video.codec ?? "—", width - 430, 80, p.textSecondary, .regular),
            (AppFormatters.resolutionDimensions(width: video.width, height: video.height), width - 345, 95, p.textSecondary, .regular),
            (AppFormatters.formatShortDate(video.modifiedAtMs), width - 245, 105, p.textSecondary, .regular),
            (video.formattedDuration, width - 135, 65, p.textPrimary, .semibold)
        ]
        for (text, x, w, color, weight) in cellValues {
            let lbl = NSTextField(labelWithString: text)
            lbl.frame = NSRect(x: x, y: 17, width: w, height: 16)
            lbl.font = .systemFont(ofSize: 12.5, weight: weight)
            lbl.textColor = color
            lbl.lineBreakMode = .byTruncatingTail
            row.addSubview(lbl)
        }

        // Quick Play & Favorite buttons
        let playRowBtn = ActionButton(frame: NSRect(x: width - 66, y: 13, width: 24, height: 24)) { [weak self] in
            self?.openVideo(at: index, in: videos)
        }
        playRowBtn.isBordered = false
        playRowBtn.image = NSImage(systemSymbolName: "play.circle.fill", accessibilityDescription: "Reproducir")
        playRowBtn.contentTintColor = p.accent
        playRowBtn.toolTip = "Reproducir"
        row.addSubview(playRowBtn)

        let favRowBtn = ActionButton(frame: NSRect(x: width - 38, y: 13, width: 24, height: 24)) { [weak self] in
            self?.store.toggleFavorite(video)
        }
        favRowBtn.isBordered = false
        favRowBtn.image = NSImage(systemSymbolName: video.isFavorite ? "heart.fill" : "heart", accessibilityDescription: "Favorito")
        favRowBtn.contentTintColor = video.isFavorite ? NSColor(hex: 0xFF4D6D) : p.textSecondary
        favRowBtn.toolTip = video.isFavorite ? "Quitar de favoritos" : "Favorito"
        row.addSubview(favRowBtn)

        let sep = NSView(frame: NSRect(x: 18, y: 49, width: width - 36, height: 1))
        sep.wantsLayer = true
        sep.layer?.backgroundColor = p.border.withAlphaComponent(0.65).cgColor
        row.addSubview(sep)
        return row
    }

    private func buildEmptyState(width: CGFloat, palette p: ThemePalette) {
        let height = max(420, contentScroll.bounds.height)
        contentHost.frame = NSRect(x: 0, y: 0, width: width, height: height)

        let title: String
        let subtitle: String
        let showScanAction: Bool

        if !store.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            title = "Sin coincidencias para \"\(store.searchQuery)\""
            subtitle = "Intenta buscar por otro nombre, formato (MP4, MKV, MOV) o resolución (4K, 1080p)."
            showScanAction = false
        } else {
            switch store.activeSection {
            case .locations:
                if store.locations.isEmpty {
                    title = "Bienvenido a VideoSpaces"
                    subtitle = "Escanea carpetas locales, discos duros externos o memorias USB para indexar y explorar tus videos en un árbol limpio sin carpetas vacías."
                    showScanAction = true
                } else {
                    title = "No hay videos en esta carpeta"
                    subtitle = "Selecciona otra subcarpeta en el árbol izquierdo o re-escanea la ubicación."
                    showScanAction = false
                }
            case .tags:
                title = "Sin videos para estos filtros"
                subtitle = "Limpia los filtros seleccionados o asigna etiquetas con clic derecho sobre cualquier video."
                showScanAction = false
            case .favorites:
                title = "Aún no tienes favoritos"
                subtitle = "Pulsa el icono de corazón en cualquier tarjeta de video para guardarlo aquí."
                showScanAction = false
            case .history:
                title = "Tu historial está vacío"
                subtitle = "Los videos que reproduzcas aparecerán aquí ordenados del más reciente al más antiguo."
                showScanAction = false
            case .settings:
                return
            }
        }

        let boxW: CGFloat = 420
        let box = FlippedRowBox(frame: NSRect(x: (width - boxW) / 2, y: max(60, (height - 230) / 2), width: boxW, height: 230))
        contentHost.addSubview(box)

        let iconWrap = NSView(frame: NSRect(x: (boxW - 72) / 2, y: 0, width: 72, height: 72))
        iconWrap.wantsLayer = true
        iconWrap.layer?.cornerRadius = 18
        iconWrap.layer?.backgroundColor = p.sidebarBg.cgColor
        iconWrap.layer?.borderWidth = 1
        iconWrap.layer?.borderColor = p.border.cgColor
        let iv = NSImageView(frame: NSRect(x: 12, y: 12, width: 48, height: 48))
        iv.image = NSApp.applicationIconImage
        iv.imageScaling = .scaleProportionallyUpOrDown
        iconWrap.addSubview(iv)
        box.addSubview(iconWrap)

        let tLbl = NSTextField(labelWithString: title)
        tLbl.frame = NSRect(x: 0, y: 88, width: boxW, height: 24)
        tLbl.alignment = .center
        tLbl.font = .systemFont(ofSize: 17, weight: .semibold)
        tLbl.textColor = p.textPrimary
        box.addSubview(tLbl)

        let sLbl = NSTextField(wrappingLabelWithString: subtitle)
        sLbl.frame = NSRect(x: 10, y: 118, width: boxW - 20, height: 54)
        sLbl.alignment = .center
        sLbl.font = .systemFont(ofSize: 13)
        sLbl.textColor = p.textSecondary
        box.addSubview(sLbl)

        if showScanAction {
            let btn = NSButton(frame: NSRect(x: (boxW - 210) / 2, y: 182, width: 210, height: 38))
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 10
            btn.layer?.backgroundColor = p.accent.cgColor
            btn.attributedTitle = NSAttributedString(
                string: "+  Escanear primera carpeta",
                attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 13, weight: .semibold)]
            )
            btn.target = self
            btn.action = #selector(scanFirstFolderTapped)
            box.addSubview(btn)
        }
    }

    // MARK: - Settings Panel

    private func buildSettingsView(width: CGFloat, palette p: ThemePalette) {
        let colW: CGFloat = min(660, width - 48)
        let leftX = (width - colW) / 2
        var y: CGFloat = 24

        func addSectionTitle(_ text: String) {
            let lbl = NSTextField(labelWithString: text)
            lbl.frame = NSRect(x: leftX + 4, y: y, width: colW, height: 18)
            lbl.font = .systemFont(ofSize: 11, weight: .bold)
            lbl.textColor = p.textSecondary
            contentHost.addSubview(lbl)
            y += 24
        }

        func addSettingRow(title: String, subtitle: String, control: NSView) {
            let card = FlippedRowBox(frame: NSRect(x: leftX, y: y, width: colW, height: 60))
            card.wantsLayer = true
            card.layer?.cornerRadius = 10
            card.layer?.backgroundColor = p.canvasBg.cgColor
            card.layer?.borderWidth = 1
            card.layer?.borderColor = p.border.cgColor

            let t = NSTextField(labelWithString: title)
            t.frame = NSRect(x: 16, y: 11, width: colW - 210, height: 18)
            t.font = .systemFont(ofSize: 13.5, weight: .semibold)
            t.textColor = p.textPrimary
            card.addSubview(t)

            let s = NSTextField(labelWithString: subtitle)
            s.frame = NSRect(x: 16, y: 31, width: colW - 210, height: 16)
            s.font = .systemFont(ofSize: 11.5)
            s.textColor = p.textSecondary
            card.addSubview(s)

            control.frame.origin = NSPoint(x: colW - control.frame.width - 16, y: (60 - control.frame.height) / 2)
            card.addSubview(control)
            contentHost.addSubview(card)
            y += 70
        }

        addSectionTitle("APARIENCIA Y EXPLORADOR")

        let themeSeg = NSSegmentedControl(labels: ["Claro", "Oscuro"], trackingMode: .selectOne, target: self, action: #selector(settingsThemeChanged(_:)))
        themeSeg.selectedSegment = store.settings.darkMode ? 1 : 0
        themeSeg.frame = NSRect(x: 0, y: 0, width: 140, height: 26)
        addSettingRow(title: "Tema de la interfaz", subtitle: "Estética clara TagSpaces o modo oscuro", control: themeSeg)

        let hoverSwitch = NSSwitch()
        hoverSwitch.state = store.settings.hoverScrubbingEnabled ? .on : .off
        hoverSwitch.target = self
        hoverSwitch.action = #selector(settingsHoverChanged(_:))
        hoverSwitch.sizeToFit()
        addSettingRow(title: "Vista previa al pasar el cursor", subtitle: "Activa Hover Scrubbing en las miniaturas de video", control: hoverSwitch)

        let subSwitch = NSSwitch()
        subSwitch.state = store.settings.includeSubfoldersInView ? .on : .off
        subSwitch.target = self
        subSwitch.action = #selector(settingsSubfoldersChanged(_:))
        subSwitch.sizeToFit()
        addSettingRow(title: "Incluir subcarpetas", subtitle: "Muestra videos de subcarpetas al seleccionar una carpeta padre", control: subSwitch)

        y += 8
        addSectionTitle("REPRODUCCIÓN")

        let playerSeg = NSSegmentedControl(labels: ["Integrado", "Nativo SO"], trackingMode: .selectOne, target: self, action: #selector(settingsPlayerChanged(_:)))
        playerSeg.selectedSegment = store.settings.playerPreference == .integrated ? 0 : 1
        playerSeg.frame = NSRect(x: 0, y: 0, width: 165, height: 26)
        addSettingRow(title: "Reproductor predeterminado", subtitle: "Al hacer doble clic en un video o reproducir carpeta", control: playerSeg)

        y += 8
        addSectionTitle("CACHÉ Y ALMACENAMIENTO")

        let clearCacheBtn = NSButton(title: "Limpiar caché", target: self, action: #selector(clearCacheTapped))
        clearCacheBtn.bezelStyle = .rounded
        clearCacheBtn.frame = NSRect(x: 0, y: 0, width: 120, height: 28)
        addSettingRow(
            title: "Caché local de miniaturas",
            subtitle: "Uso actual: \(AppFormatters.formatBytes(store.cacheSizeBytes))",
            control: clearCacheBtn
        )

        let clearHistBtn = NSButton(title: "Borrar historial", target: self, action: #selector(clearHistoryTapped))
        clearHistBtn.bezelStyle = .rounded
        clearHistBtn.frame = NSRect(x: 0, y: 0, width: 120, height: 28)
        addSettingRow(
            title: "Historial de reproducción",
            subtitle: "Elimina el registro local de videos reproducidos recientemente",
            control: clearHistBtn
        )

        contentHost.frame = NSRect(x: 0, y: 0, width: width, height: max(contentScroll.bounds.height, y + 40))
    }

    // MARK: - Floating Perspective Switcher

    private func rebuildPerspectiveSwitcher(palette p: ThemePalette) {
        perspectiveBar.subviews.forEach { $0.removeFromSuperview() }
        perspectiveBar.layer?.backgroundColor = p.canvasBg.cgColor
        perspectiveBar.layer?.borderColor = p.border.cgColor

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        perspectiveBar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: perspectiveBar.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: perspectiveBar.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: perspectiveBar.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: perspectiveBar.trailingAnchor, constant: -4)
        ])

        let modes: [(ViewPerspective, String, String)] = [
            (.grid, "square.grid.2x2", "Cuadrícula"),
            (.list, "list.bullet", "Lista detallada"),
            (.gallery, "photo.on.rectangle.angled", "Galería inmersiva")
        ]

        for (mode, sym, tip) in modes {
            let active = store.perspective == mode
            let btn = ClickableRowView()
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 8
            btn.layer?.backgroundColor = active ? p.accentSoft.cgColor : NSColor.clear.cgColor
            btn.toolTip = tip
            btn.onClick = { [weak self] in self?.store.setPerspective(mode) }
            btn.translatesAutoresizingMaskIntoConstraints = false

            let iv = NSImageView(image: NSImage(systemSymbolName: sym, accessibilityDescription: tip)!)
            iv.contentTintColor = active ? p.accent : p.textSecondary
            iv.translatesAutoresizingMaskIntoConstraints = false
            btn.addSubview(iv)
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 34),
                btn.heightAnchor.constraint(equalToConstant: 32),
                iv.centerXAnchor.constraint(equalTo: btn.centerXAnchor),
                iv.centerYAnchor.constraint(equalTo: btn.centerYAnchor)
            ])
            stack.addArrangedSubview(btn)
        }
    }

    // MARK: - Playback & Folder Playlist

    private func openVideo(at index: Int, in playlist: [VideoItem], showQueue: Bool = false) {
        guard index >= 0 && index < playlist.count else { return }
        let video = playlist[index]
        guard FileManager.default.fileExists(atPath: video.filePath) else {
            let alert = NSAlert()
            alert.messageText = "Archivo no disponible"
            alert.informativeText = "Verifica si la unidad externa o memoria USB está conectada."
            alert.runModal()
            return
        }

        if store.settings.playerPreference == .nativeSystem && !showQueue {
            store.recordPlayed(video)
            NSWorkspace.shared.open(URL(fileURLWithPath: video.filePath))
            return
        }

        let validPlaylist = playlist.filter { FileManager.default.fileExists(atPath: $0.filePath) }
        guard !validPlaylist.isEmpty else { return }
        let startIdx = validPlaylist.firstIndex(where: { $0.id == video.id }) ?? 0

        closeCurrentPlayer()

        let playerWC = VideoPlayerWindowController(
            playlist: validPlaylist,
            startIndex: startIdx,
            sortOrderLabel: store.sortBy.label,
            store: store,
            showQueueByDefault: showQueue
        )
        playerWC.onClosed = { [weak self, weak playerWC] in
            if self?.currentPlayer === playerWC {
                self?.currentPlayer = nil
            }
        }
        currentPlayer = playerWC
        playerWC.showWindow(nil)
    }

    private func playOrderedFolder(locationId: Int64, folderPath: String) {
        let ordered = store.orderedVideos(forLocationId: locationId, folderPath: folderPath)
        guard !ordered.isEmpty else { return }
        openVideo(at: 0, in: ordered, showQueue: true)
    }

    private func closeCurrentPlayer() {
        guard let old = currentPlayer else { return }
        currentPlayer = nil
        old.onClosed = nil
        old.shutdown()
        old.close()
    }

    private func openVideoNative(_ video: VideoItem) {
        closeCurrentPlayer()
        store.recordPlayed(video)
        NSWorkspace.shared.open(URL(fileURLWithPath: video.filePath))
    }

    private func showLocationProperties(_ loc: ScannedLocation) {
        let alert = NSAlert()
        alert.messageText = loc.name
        alert.informativeText = """
        Ruta: \(loc.rootPath)
        Estado: \(loc.isConnected ? "Conectado" : "Desconectado")
        Tipo: \(loc.isExternalDrive ? "Unidad externa / USB" : "Almacenamiento local")
        Videos indexados: \(loc.videoCount)
        Duración total: \(AppFormatters.formatDuration(loc.totalDurationMs > 0 ? loc.totalDurationMs : nil))
        Espacio total: \(AppFormatters.formatBytes(loc.totalSizeBytes))
        Último escaneo: \(AppFormatters.formatDate(loc.lastScannedAtMs))
        """
        alert.addButton(withTitle: "Cerrar")
        alert.runModal()
    }

    private func showVideoTagsDialog(_ video: VideoItem) {
        let alert = NSAlert()
        alert.messageText = "Etiquetas — \(video.fileName)"
        alert.informativeText = "Selecciona las etiquetas para este video:"
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        var checkboxes: [(Int64, NSButton)] = []
        for tag in store.tags {
            let cb = NSButton(checkboxWithTitle: tag.name, target: nil, action: nil)
            cb.state = video.tagIds.contains(tag.id) ? .on : .off
            stack.addArrangedSubview(cb)
            checkboxes.append((tag.id, cb))
        }
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: max(30, store.tags.count * 24))
        alert.accessoryView = stack

        if alert.runModal() == .alertFirstButtonReturn {
            let selected = checkboxes.compactMap { $0.1.state == .on ? $0.0 : nil }
            store.updateVideoTags(video, tagIds: selected)
        }
    }

    // MARK: - Actions & Search Delegate

    func controlTextDidChange(_ obj: Notification) {
        store.setSearchQuery(searchField.stringValue)
    }

    @objc private func toggleSidebarTapped() { store.toggleSidebar() }
    @objc private func goBackTapped() { store.goBack() }
    @objc private func goForwardTapped() { store.goForward() }
    @objc private func checkConnectivityTapped() { store.refreshConnectivity(notify: true) }
    @objc private func probeCurrentFolderTapped() { store.probeCurrentFolder() }

    private func showProbeDecisionAlert(locationName: String, locationId: Int64, estimate: ProbeEstimate) {
        let alert = NSAlert()
        alert.alertStyle = estimate.hasEnoughSpace ? .informational : .warning
        alert.messageText = "Biblioteca lista (\(estimate.videoCount) videos sin miniaturas)"

        let freeText = estimate.availableDiskBytes > 0
            ? AppFormatters.formatBytes(estimate.availableDiskBytes)
            : "Desconocido"
        let spaceWarning = estimate.hasEnoughSpace
            ? ""
            : "\n⚠︎ El espacio estimado supera el 85% del disco disponible. Se recomienda generar solo por carpeta."

        alert.informativeText = """
        Ya puedes navegar, buscar y reproducir tus videos en "\(locationName)".

        Pre-cálculo para generar miniaturas y metadatos de los \(estimate.videoCount) videos:
        • Espacio estimado en caché: ~\(AppFormatters.formatBytes(estimate.estimatedBytes))
        • Espacio libre en disco: \(freeText)
        • Tiempo estimado: \(AppFormatters.formatEta(estimate.estimatedSeconds))\(spaceWarning)

        ¿Cómo deseas continuar?
        """

        alert.addButton(withTitle: "Generar solo al entrar a cada carpeta")
        alert.addButton(withTitle: "Posponer para otro momento")
        if estimate.hasEnoughSpace {
            alert.addButton(withTitle: "Generar todo ahora")
        }

        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self] resp in
            if estimate.hasEnoughSpace && resp == .alertThirdButtonReturn {
                self?.store.probeLocationPendingVideos(locationId: locationId, locationName: locationName)
            }
        }

        if let win = window {
            alert.beginSheetModal(for: win, completionHandler: handleResponse)
        } else {
            handleResponse(alert.runModal())
        }
    }
    @objc private func clearFiltersTapped() { store.clearFilters() }
    @objc private func scanFirstFolderTapped() { store.pickAndScanFolder(window: window) }

    @objc private func playCurrentFolderTapped() {
        let videos = store.playbackQueue
        guard !videos.isEmpty else { return }
        openVideo(at: 0, in: videos, showQueue: true)
    }

    @objc private func breadcrumbTapped(_ sender: BreadcrumbButton) {
        guard let locId = store.selectedLocationId else { return }
        store.selectFolder(locationId: locId, folderPath: sender.folderPath)
    }

    @objc private func sortChanged(_ sender: NSPopUpButton) {
        let all = VideoSortBy.allCases
        let idx = sender.indexOfSelectedItem
        if idx >= 0 && idx < all.count {
            store.setSortBy(all[idx])
        }
    }

    @objc private func createTagTapped() {
        let alert = NSAlert()
        alert.messageText = "Nueva etiqueta"
        alert.informativeText = "Introduce el nombre de la etiqueta:"
        alert.addButton(withTitle: "Crear")
        alert.addButton(withTitle: "Cancelar")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        input.placeholderString = "Ej. Drone, B-Roll, Viajes..."
        alert.accessoryView = input
        if alert.runModal() == .alertFirstButtonReturn {
            let swatches: [UInt32] = [0x10B981, 0x3B82F6, 0xF59E0B, 0xEF4444, 0x8B5CF6, 0xEC4899]
            let color = swatches[store.tags.count % swatches.count]
            store.createTag(name: input.stringValue, colorHex: color)
        }
    }

    @objc private func settingsThemeChanged(_ sender: NSSegmentedControl) {
        var next = store.settings
        next.darkMode = sender.selectedSegment == 1
        store.updateSettings(next)
    }

    @objc private func settingsHoverChanged(_ sender: NSSwitch) {
        var next = store.settings
        next.hoverScrubbingEnabled = sender.state == .on
        store.updateSettings(next)
    }

    @objc private func settingsSubfoldersChanged(_ sender: NSSwitch) {
        var next = store.settings
        next.includeSubfoldersInView = sender.state == .on
        store.updateSettings(next)
    }

    @objc private func settingsPlayerChanged(_ sender: NSSegmentedControl) {
        var next = store.settings
        next.playerPreference = sender.selectedSegment == 0 ? .integrated : .nativeSystem
        store.updateSettings(next)
    }

    @objc private func clearCacheTapped() { store.clearThumbnailCache() }
    @objc private func clearHistoryTapped() { store.clearHistory() }
}

private final class LayoutAwarePane: NSView {
    var onLayout: (() -> Void)?
    override func layout() {
        super.layout()
        onLayout?()
    }
}

private final class FlippedContentCanvas: NSView {
    override var isFlipped: Bool { true }
    /// Fired when the user clicks empty space (outside any card/row).
    var onBackgroundClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
        onBackgroundClick?()
    }
}

private final class FlippedRowBox: NSView {
    override var isFlipped: Bool { true }
}

private final class BreadcrumbButton: NSButton {
    let folderPath: String
    init(title: String, path: String) {
        self.folderPath = path
        super.init(frame: .zero)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }
}

private final class DetailedListRowView: NSView {
    override var isFlipped: Bool { true }
    private let hoverBg: NSColor
    private var trackingArea: NSTrackingArea?
    var onDoubleClick: (() -> Void)?
    var restingBg: NSColor = .clear {
        didSet { layer?.backgroundColor = restingBg.cgColor }
    }

    init(frame: NSRect, hoverBg: NSColor) {
        self.hoverBg = hoverBg
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = hoverBg.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = restingBg.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
        }
    }
}

private final class ActionButton: NSButton {
    private let handler: () -> Void
    init(frame: NSRect, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(frame: frame)
        self.target = self
        self.action = #selector(invoked)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func invoked() { handler() }
}
