import Cocoa

/// Left TagSpaces-inspired Explorer sidebar:
/// Logo + Version + Theme Toggle + "+ Escanear carpeta" +
/// "UBICACIONES ESCANEADAS" in full Explorer tree format + Bottom Status Card + Bottom Dock.
final class SidebarView: NSView {
    private let store: LibraryStore
    weak var hostWindow: NSWindow?

    var onShowProperties: ((ScannedLocation) -> Void)?
    var onPlayFolder: ((Int64, String, String) -> Void)?

    private var expandedLocations = Set<Int64>()
    private var expandedFolders = Set<String>()

    private let headerBox = NSView()
    private let treeScroll = NSScrollView()
    private let treeCanvas = FlippedTreeCanvas()
    private let statusContainer = NSView()
    private let dockStack = NSStackView()
    private let rightBorder = NSView()

    init(store: LibraryStore) {
        self.store = store
        super.init(frame: .zero)
        wantsLayer = true
        setupLayout()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupLayout() {
        headerBox.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBox)

        treeScroll.drawsBackground = false
        treeScroll.hasVerticalScroller = true
        treeScroll.autohidesScrollers = true
        treeScroll.borderType = .noBorder
        treeScroll.documentView = treeCanvas
        treeScroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(treeScroll)

        statusContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusContainer)

        dockStack.orientation = .horizontal
        dockStack.distribution = .fillEqually
        dockStack.spacing = 2
        dockStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dockStack)

        rightBorder.wantsLayer = true
        rightBorder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rightBorder)

        NSLayoutConstraint.activate([
            headerBox.topAnchor.constraint(equalTo: topAnchor),
            headerBox.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),

            treeScroll.topAnchor.constraint(equalTo: headerBox.bottomAnchor),
            treeScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            treeScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
            treeScroll.bottomAnchor.constraint(equalTo: statusContainer.topAnchor),

            statusContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            statusContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            statusContainer.bottomAnchor.constraint(equalTo: dockStack.topAnchor, constant: -8),

            dockStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            dockStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            dockStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            dockStack.heightAnchor.constraint(equalToConstant: 46),

            rightBorder.topAnchor.constraint(equalTo: topAnchor),
            rightBorder.bottomAnchor.constraint(equalTo: bottomAnchor),
            rightBorder.trailingAnchor.constraint(equalTo: trailingAnchor),
            rightBorder.widthAnchor.constraint(equalToConstant: 1)
        ])
    }

    override func layout() {
        super.layout()
        rebuildTree(palette: store.palette)
    }

    func refresh() {
        let p = store.palette
        layer?.backgroundColor = p.sidebarBg.cgColor
        rightBorder.layer?.backgroundColor = p.border.cgColor

        if let activeLoc = store.selectedLocationId {
            expandedLocations.insert(activeLoc)
        }

        rebuildHeader(palette: p)
        rebuildTree(palette: p)
        rebuildStatusCard(palette: p)
        rebuildDock(palette: p)
    }

    /// Lightweight update for scan progress without rebuilding the folder tree or header.
    func refreshStatusOnly() {
        rebuildStatusCard(palette: store.palette)
    }

    // MARK: - Header

    private func rebuildHeader(palette p: ThemePalette) {
        headerBox.subviews.forEach { $0.removeFromSuperview() }

        let logoView = NSImageView()
        logoView.imageScaling = .scaleProportionallyUpOrDown
        if let appIcon = NSApp.applicationIconImage {
            logoView.image = appIcon
        }
        logoView.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: AppConstants.appName)
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.textColor = p.textPrimary
        title.translatesAutoresizingMaskIntoConstraints = false

        let versionPill = NSView()
        versionPill.wantsLayer = true
        versionPill.layer?.cornerRadius = 5
        versionPill.layer?.backgroundColor = p.border.withAlphaComponent(0.75).cgColor
        versionPill.translatesAutoresizingMaskIntoConstraints = false
        let vLbl = NSTextField(labelWithString: AppConstants.appVersion)
        vLbl.font = .systemFont(ofSize: 10, weight: .semibold)
        vLbl.textColor = p.textSecondary
        vLbl.translatesAutoresizingMaskIntoConstraints = false
        versionPill.addSubview(vLbl)
        NSLayoutConstraint.activate([
            vLbl.topAnchor.constraint(equalTo: versionPill.topAnchor, constant: 2),
            vLbl.bottomAnchor.constraint(equalTo: versionPill.bottomAnchor, constant: -2),
            vLbl.leadingAnchor.constraint(equalTo: versionPill.leadingAnchor, constant: 6),
            vLbl.trailingAnchor.constraint(equalTo: versionPill.trailingAnchor, constant: -6)
        ])

        let themeBtn = NSButton()
        themeBtn.isBordered = false
        themeBtn.image = NSImage(
            systemSymbolName: p.isDark ? "sun.max" : "moon",
            accessibilityDescription: "Cambiar tema"
        )
        themeBtn.contentTintColor = p.textSecondary
        themeBtn.toolTip = p.isDark ? "Cambiar a modo claro" : "Cambiar a modo oscuro"
        themeBtn.target = self
        themeBtn.action = #selector(toggleThemeTapped)
        themeBtn.translatesAutoresizingMaskIntoConstraints = false

        let scanBtn = NSButton()
        scanBtn.isBordered = false
        scanBtn.wantsLayer = true
        scanBtn.layer?.cornerRadius = 9
        scanBtn.layer?.backgroundColor = store.scanProgress.isScanning
            ? p.accent.withAlphaComponent(0.45).cgColor
            : p.accent.cgColor
        scanBtn.isEnabled = !store.scanProgress.isScanning
        scanBtn.target = self
        scanBtn.action = #selector(scanFolderTapped)
        scanBtn.translatesAutoresizingMaskIntoConstraints = false

        scanBtn.attributedTitle = NSAttributedString(
            string: "+  Escanear carpeta",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold)
            ]
        )

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = p.border.cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false

        headerBox.addSubview(logoView)
        headerBox.addSubview(title)
        headerBox.addSubview(versionPill)
        headerBox.addSubview(themeBtn)
        headerBox.addSubview(scanBtn)
        headerBox.addSubview(divider)

        NSLayoutConstraint.activate([
            logoView.topAnchor.constraint(equalTo: headerBox.topAnchor, constant: 14),
            logoView.leadingAnchor.constraint(equalTo: headerBox.leadingAnchor, constant: 14),
            logoView.widthAnchor.constraint(equalToConstant: 28),
            logoView.heightAnchor.constraint(equalToConstant: 28),

            title.centerYAnchor.constraint(equalTo: logoView.centerYAnchor),
            title.leadingAnchor.constraint(equalTo: logoView.trailingAnchor, constant: 9),

            versionPill.centerYAnchor.constraint(equalTo: logoView.centerYAnchor),
            versionPill.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 6),

            themeBtn.centerYAnchor.constraint(equalTo: logoView.centerYAnchor),
            themeBtn.trailingAnchor.constraint(equalTo: headerBox.trailingAnchor, constant: -12),
            themeBtn.widthAnchor.constraint(equalToConstant: 28),
            themeBtn.heightAnchor.constraint(equalToConstant: 28),

            scanBtn.topAnchor.constraint(equalTo: logoView.bottomAnchor, constant: 12),
            scanBtn.leadingAnchor.constraint(equalTo: headerBox.leadingAnchor, constant: 14),
            scanBtn.trailingAnchor.constraint(equalTo: headerBox.trailingAnchor, constant: -14),
            scanBtn.heightAnchor.constraint(equalToConstant: 36),

            divider.topAnchor.constraint(equalTo: scanBtn.bottomAnchor, constant: 12),
            divider.leadingAnchor.constraint(equalTo: headerBox.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: headerBox.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
            divider.bottomAnchor.constraint(equalTo: headerBox.bottomAnchor)
        ])
    }

    // MARK: - Explorer Tree (Explicit Frame-Based Flipped Layout)

    private func rebuildTree(palette p: ThemePalette) {
        treeCanvas.subviews.forEach { $0.removeFromSuperview() }
        let width = max(260, treeScroll.bounds.width > 10 ? treeScroll.bounds.width : 284)
        var y: CGFloat = 10

        // Section Header: UBICACIONES ESCANEADAS
        let secTitle = NSTextField(labelWithString: "UBICACIONES ESCANEADAS")
        secTitle.frame = NSRect(x: 14, y: y, width: width - 54, height: 16)
        secTitle.font = .systemFont(ofSize: 10.5, weight: .bold)
        secTitle.textColor = p.textSecondary
        treeCanvas.addSubview(secTitle)

        let secCount = NSTextField(labelWithString: "\(store.locations.count)")
        secCount.frame = NSRect(x: width - 40, y: y, width: 26, height: 16)
        secCount.alignment = .right
        secCount.font = .systemFont(ofSize: 10.5, weight: .semibold)
        secCount.textColor = p.textSecondary
        treeCanvas.addSubview(secCount)
        y += 24

        if store.locations.isEmpty {
            let emptyLbl = NSTextField(wrappingLabelWithString: "Aún no has agregado carpetas o discos externos. Usa \"+ Escanear carpeta\" para comenzar.")
            emptyLbl.frame = NSRect(x: 14, y: y, width: width - 28, height: 56)
            emptyLbl.font = .systemFont(ofSize: 12)
            emptyLbl.textColor = p.textSecondary
            treeCanvas.addSubview(emptyLbl)
            y += 64
        } else {
            for loc in store.locations {
                let children = store.folderTrees[loc.id] ?? []
                let isExpanded = expandedLocations.contains(loc.id)
                let isSelected = store.activeSection == .locations &&
                    store.selectedLocationId == loc.id &&
                    store.selectedFolderPath == loc.rootPath

                let rowH: CGFloat = loc.isConnected ? 34 : 46
                let row = makeLocationRow(
                    frame: NSRect(x: 8, y: y, width: width - 16, height: rowH),
                    loc: loc,
                    hasChildren: !children.isEmpty,
                    isExpanded: isExpanded,
                    isSelected: isSelected,
                    palette: p
                )
                treeCanvas.addSubview(row)
                y += rowH + 3

                if isExpanded && !children.isEmpty {
                    for node in children {
                        appendFolderRows(node: node, depth: 1, width: width, y: &y, isConnected: loc.isConnected, palette: p)
                    }
                }
            }
        }

        let minH = max(treeScroll.bounds.height, y + 12)
        treeCanvas.frame = NSRect(x: 0, y: 0, width: width, height: minH)
    }

    private func makeLocationRow(
        frame: NSRect,
        loc: ScannedLocation,
        hasChildren: Bool,
        isExpanded: Bool,
        isSelected: Bool,
        palette p: ThemePalette
    ) -> NSView {
        let row = ExplorerRowView(
            frame: frame,
            isSelected: isSelected,
            hoverBg: p.border.withAlphaComponent(0.45),
            selectedBg: p.accentSoft
        )
        row.alphaValue = loc.isConnected ? 1.0 : 0.62
        row.onClick = { [weak self] in
            self?.store.selectLocation(loc)
            if hasChildren { self?.expandedLocations.insert(loc.id) }
        }
        row.onDoubleClick = { [weak self] in
            if hasChildren {
                if self?.expandedLocations.contains(loc.id) == true {
                    self?.expandedLocations.remove(loc.id)
                } else {
                    self?.expandedLocations.insert(loc.id)
                }
                self?.refresh()
            } else {
                self?.onPlayFolder?(loc.id, loc.rootPath, loc.name)
            }
        }
        row.menuProvider = { [weak self] in
            self?.buildLocationContextMenu(for: loc)
        }

        let w = frame.width
        let centerY = loc.isConnected ? (frame.height - 16) / 2 : 7

        // Disclosure chevron
        if hasChildren {
            let chev = NSButton(frame: NSRect(x: 4, y: centerY - 1, width: 18, height: 18))
            chev.isBordered = false
            chev.image = NSImage(systemSymbolName: isExpanded ? "chevron.down" : "chevron.right", accessibilityDescription: nil)
            chev.contentTintColor = p.textSecondary
            chev.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            chev.target = self
            chev.action = #selector(toggleLocationExpand(_:))
            chev.tag = Int(loc.id)
            row.addSubview(chev)
        }

        // Drive / Folder Icon
        let iconName = loc.isExternalDrive ? "externaldrive.fill" : (isExpanded ? "folder.fill" : "folder")
        let icon = NSImageView(frame: NSRect(x: 24, y: centerY, width: 16, height: 16))
        icon.image = NSImage(systemSymbolName: iconName, accessibilityDescription: nil)
        icon.contentTintColor = isSelected ? p.accent : (loc.isExternalDrive ? p.accent : p.textPrimary)
        row.addSubview(icon)

        // Menu button (⋮) on right
        let menuBtn = LocationMenuButton(location: loc)
        menuBtn.frame = NSRect(x: w - 26, y: (frame.height - 22) / 2, width: 22, height: 22)
        menuBtn.isBordered = false
        menuBtn.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Opciones")
        menuBtn.contentTintColor = p.textSecondary
        menuBtn.toolTip = "Opciones de ubicación"
        menuBtn.target = self
        menuBtn.action = #selector(showLocationMenu(_:))
        row.addSubview(menuBtn)

        // Video count pill
        let countText = "\(loc.videoCount)"
        let badgeW: CGFloat = max(24, CGFloat(countText.count * 7 + 12))
        let badgeBox = NSView(frame: NSRect(x: w - 28 - badgeW, y: (frame.height - 18) / 2, width: badgeW, height: 18))
        badgeBox.wantsLayer = true
        badgeBox.layer?.cornerRadius = 9
        badgeBox.layer?.backgroundColor = isSelected
            ? p.accent.withAlphaComponent(0.18).cgColor
            : p.border.withAlphaComponent(0.75).cgColor
        let badgeLbl = NSTextField(labelWithString: countText)
        badgeLbl.frame = NSRect(x: 0, y: 2, width: badgeW, height: 14)
        badgeLbl.alignment = .center
        badgeLbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        badgeLbl.textColor = isSelected ? p.accent : p.textSecondary
        badgeBox.addSubview(badgeLbl)
        row.addSubview(badgeBox)

        // Location name
        let nameX: CGFloat = 46
        let nameW = max(60, badgeBox.frame.minX - nameX - 6)
        let nameLbl = NSTextField(labelWithString: loc.name)
        nameLbl.frame = NSRect(x: nameX, y: centerY - 1, width: nameW, height: 18)
        nameLbl.font = .systemFont(ofSize: 13, weight: isSelected ? .semibold : .medium)
        nameLbl.textColor = isSelected ? p.accent : p.textPrimary
        nameLbl.lineBreakMode = .byTruncatingTail
        row.addSubview(nameLbl)

        if !loc.isConnected {
            let disLbl = NSTextField(labelWithString: "● Desconectado")
            disLbl.frame = NSRect(x: nameX, y: 25, width: nameW, height: 14)
            disLbl.font = .systemFont(ofSize: 10, weight: .medium)
            disLbl.textColor = p.warning
            row.addSubview(disLbl)
        }

        return row
    }

    private func appendFolderRows(
        node: FolderNode,
        depth: Int,
        width: CGFloat,
        y: inout CGFloat,
        isConnected: Bool,
        palette p: ThemePalette
    ) {
        let isExpanded = expandedFolders.contains(node.path)
        let isSelected = store.activeSection == .locations &&
            store.selectedLocationId == node.locationId &&
            store.selectedFolderPath == node.path

        let rowH: CGFloat = 28
        let row = ExplorerRowView(
            frame: NSRect(x: 8, y: y, width: width - 16, height: rowH),
            isSelected: isSelected,
            hoverBg: p.border.withAlphaComponent(0.4),
            selectedBg: p.accentSoft
        )
        row.alphaValue = isConnected ? 1.0 : 0.55
        row.onClick = { [weak self] in
            self?.store.selectFolder(locationId: node.locationId, folderPath: node.path)
            if node.hasChildren { self?.expandedFolders.insert(node.path) }
        }
        row.onDoubleClick = { [weak self] in
            self?.onPlayFolder?(node.locationId, node.path, node.name)
        }
        row.menuProvider = { [weak self] in
            self?.buildFolderContextMenu(for: node)
        }

        let w = row.frame.width
        let indent = CGFloat(10 + depth * 14)

        // Subtle Explorer tree guide line
        let guide = NSView(frame: NSRect(x: indent - 7, y: 0, width: 1, height: rowH))
        guide.wantsLayer = true
        guide.layer?.backgroundColor = p.border.cgColor
        row.addSubview(guide)

        if node.hasChildren {
            let chev = FolderToggleButton(path: node.path)
            chev.frame = NSRect(x: indent, y: 5, width: 16, height: 18)
            chev.isBordered = false
            chev.image = NSImage(systemSymbolName: isExpanded ? "chevron.down" : "chevron.right", accessibilityDescription: nil)
            chev.contentTintColor = p.textSecondary
            chev.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
            chev.target = self
            chev.action = #selector(toggleFolderExpand(_:))
            row.addSubview(chev)
        }

        let icon = NSImageView(frame: NSRect(x: indent + 18, y: 6, width: 15, height: 15))
        icon.image = NSImage(systemSymbolName: isExpanded ? "folder.fill" : "folder", accessibilityDescription: nil)
        icon.contentTintColor = isSelected ? p.accent : p.textSecondary
        row.addSubview(icon)

        let countText = "(\(node.totalVideoCount))"
        let countW: CGFloat = max(28, CGFloat(countText.count * 7 + 4))
        let countLbl = NSTextField(labelWithString: countText)
        countLbl.frame = NSRect(x: w - countW - 8, y: 6, width: countW, height: 15)
        countLbl.alignment = .right
        countLbl.font = .systemFont(ofSize: 11, weight: .medium)
        countLbl.textColor = isSelected ? p.accent : p.textSecondary
        row.addSubview(countLbl)

        let nameX = indent + 38
        let nameW = max(50, countLbl.frame.minX - nameX - 6)
        let label = NSTextField(labelWithString: node.name)
        label.frame = NSRect(x: nameX, y: 5, width: nameW, height: 17)
        label.font = .systemFont(ofSize: 12.5, weight: isSelected ? .semibold : .regular)
        label.textColor = isSelected ? p.accent : p.textPrimary
        label.lineBreakMode = .byTruncatingTail
        row.addSubview(label)

        treeCanvas.addSubview(row)
        y += rowH + 2

        if isExpanded && node.hasChildren {
            for child in node.children {
                appendFolderRows(node: child, depth: depth + 1, width: width, y: &y, isConnected: isConnected, palette: p)
            }
        }
    }

    // MARK: - Context Menus

    private func buildLocationContextMenu(for loc: ScannedLocation) -> NSMenu {
        let menu = NSMenu()

        let playFolder = NSMenuItem(
            title: "Reproducir carpeta (\(store.sortBy.label))",
            action: #selector(menuPlayLocation(_:)),
            keyEquivalent: ""
        )
        playFolder.target = self
        playFolder.representedObject = loc
        playFolder.isEnabled = loc.isConnected && loc.videoCount > 0
        menu.addItem(playFolder)

        let probeLoc = NSMenuItem(
            title: "Calcular miniaturas y metadatos (incl. subcarpetas)",
            action: #selector(menuProbeLocation(_:)),
            keyEquivalent: ""
        )
        probeLoc.target = self
        probeLoc.representedObject = loc
        probeLoc.isEnabled = loc.isConnected && loc.videoCount > 0 && !store.scanProgress.isScanning
        menu.addItem(probeLoc)

        menu.addItem(.separator())

        let rescan = NSMenuItem(title: "Re-escanear", action: #selector(menuRescan(_:)), keyEquivalent: "")
        rescan.target = self
        rescan.representedObject = loc
        rescan.isEnabled = loc.isConnected && !store.scanProgress.isScanning
        menu.addItem(rescan)

        let reveal = NSMenuItem(title: "Abrir en Finder", action: #selector(menuRevealLocation(_:)), keyEquivalent: "")
        reveal.target = self
        reveal.representedObject = loc
        reveal.isEnabled = loc.isConnected
        menu.addItem(reveal)

        let props = NSMenuItem(title: "Propiedades", action: #selector(menuProperties(_:)), keyEquivalent: "")
        props.target = self
        props.representedObject = loc
        menu.addItem(props)

        menu.addItem(.separator())

        let remove = NSMenuItem(title: "Desvincular", action: #selector(menuRemove(_:)), keyEquivalent: "")
        remove.target = self
        remove.representedObject = loc
        menu.addItem(remove)
        return menu
    }

    private func buildFolderContextMenu(for node: FolderNode) -> NSMenu {
        let menu = NSMenu()
        let playItem = NSMenuItem(
            title: "Reproducir carpeta (\(store.sortBy.label))",
            action: #selector(menuPlayFolderNode(_:)),
            keyEquivalent: ""
        )
        playItem.target = self
        playItem.representedObject = node
        menu.addItem(playItem)

        let probeItem = NSMenuItem(
            title: "Calcular miniaturas y metadatos (incl. subcarpetas)",
            action: #selector(menuProbeFolderNode(_:)),
            keyEquivalent: ""
        )
        probeItem.target = self
        probeItem.representedObject = node
        probeItem.isEnabled = !store.scanProgress.isScanning
        menu.addItem(probeItem)

        menu.addItem(.separator())

        let revealItem = NSMenuItem(
            title: "Abrir en Finder",
            action: #selector(menuRevealFolderNode(_:)),
            keyEquivalent: ""
        )
        revealItem.target = self
        revealItem.representedObject = node
        menu.addItem(revealItem)
        return menu
    }

    // MARK: - Bottom Status Card

    private func rebuildStatusCard(palette p: ThemePalette) {
        statusContainer.subviews.forEach { $0.removeFromSuperview() }

        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = p.canvasBg.cgColor
        card.layer?.borderWidth = 1
        card.layer?.borderColor = p.border.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        statusContainer.addSubview(card)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: statusContainer.topAnchor),
            card.bottomAnchor.constraint(equalTo: statusContainer.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: statusContainer.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: statusContainer.trailingAnchor)
        ])

        if store.scanProgress.isScanning {
            let phaseLbl = NSTextField(labelWithString: store.scanProgress.phaseLabel)
            phaseLbl.font = .systemFont(ofSize: 12, weight: .semibold)
            phaseLbl.textColor = p.textPrimary
            phaseLbl.lineBreakMode = .byTruncatingTail
            phaseLbl.translatesAutoresizingMaskIntoConstraints = false

            let cancelBtn = NSButton(title: "Cancelar", target: self, action: #selector(cancelScanTapped))
            cancelBtn.isBordered = false
            cancelBtn.contentTintColor = p.danger
            cancelBtn.font = .systemFont(ofSize: 11, weight: .semibold)
            cancelBtn.translatesAutoresizingMaskIntoConstraints = false

            let bar = NSProgressIndicator()
            bar.style = .bar
            bar.isIndeterminate = store.scanProgress.fraction == nil
            if let f = store.scanProgress.fraction {
                bar.minValue = 0
                bar.maxValue = 1
                bar.doubleValue = f
            } else {
                bar.startAnimation(nil)
            }
            bar.translatesAutoresizingMaskIntoConstraints = false

            let fileText = store.scanProgress.currentFileName.isEmpty ? store.scanProgress.locationName : store.scanProgress.currentFileName
            let subLbl = NSTextField(labelWithString: fileText)
            subLbl.font = .systemFont(ofSize: 11)
            subLbl.textColor = p.textSecondary
            subLbl.lineBreakMode = .byTruncatingMiddle
            subLbl.translatesAutoresizingMaskIntoConstraints = false

            let countText = store.scanProgress.fraction != nil
                ? "\(store.scanProgress.processedVideos)/\(store.scanProgress.discoveredVideos)"
                : "\(store.scanProgress.discoveredVideos)"
            let countLbl = NSTextField(labelWithString: countText)
            countLbl.font = .systemFont(ofSize: 11, weight: .semibold)
            countLbl.textColor = p.textSecondary
            countLbl.translatesAutoresizingMaskIntoConstraints = false

            card.addSubview(phaseLbl)
            card.addSubview(cancelBtn)
            card.addSubview(bar)
            card.addSubview(subLbl)
            card.addSubview(countLbl)

            NSLayoutConstraint.activate([
                phaseLbl.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
                phaseLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                phaseLbl.trailingAnchor.constraint(lessThanOrEqualTo: cancelBtn.leadingAnchor, constant: -6),

                cancelBtn.centerYAnchor.constraint(equalTo: phaseLbl.centerYAnchor),
                cancelBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

                bar.topAnchor.constraint(equalTo: phaseLbl.bottomAnchor, constant: 8),
                bar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                bar.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

                subLbl.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 6),
                subLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                subLbl.trailingAnchor.constraint(lessThanOrEqualTo: countLbl.leadingAnchor, constant: -6),
                subLbl.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),

                countLbl.centerYAnchor.constraint(equalTo: subLbl.centerYAnchor),
                countLbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10)
            ])
        } else {
            let iconBox = NSView()
            iconBox.wantsLayer = true
            iconBox.layer?.cornerRadius = 8
            iconBox.layer?.backgroundColor = p.accentSoft.cgColor
            iconBox.translatesAutoresizingMaskIntoConstraints = false
            let icon = NSImageView(image: NSImage(systemSymbolName: "film.stack", accessibilityDescription: nil)!)
            icon.contentTintColor = p.accent
            icon.translatesAutoresizingMaskIntoConstraints = false
            iconBox.addSubview(icon)

            let vCount = store.totalLibraryVideos
            let mainLbl = NSTextField(labelWithString: "\(vCount) \(vCount == 1 ? "video" : "videos")")
            mainLbl.font = .systemFont(ofSize: 12.5, weight: .semibold)
            mainLbl.textColor = p.textPrimary
            mainLbl.translatesAutoresizingMaskIntoConstraints = false

            let sizeLbl = NSTextField(labelWithString: "\(AppFormatters.formatBytes(store.totalLibraryBytes)) indexados")
            sizeLbl.font = .systemFont(ofSize: 11)
            sizeLbl.textColor = p.textSecondary
            sizeLbl.translatesAutoresizingMaskIntoConstraints = false

            let refreshBtn = NSButton()
            refreshBtn.isBordered = false
            refreshBtn.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Verificar unidades")
            refreshBtn.contentTintColor = p.textSecondary
            refreshBtn.toolTip = "Verificar discos conectados"
            refreshBtn.target = self
            refreshBtn.action = #selector(refreshDrivesTapped)
            refreshBtn.translatesAutoresizingMaskIntoConstraints = false

            card.addSubview(iconBox)
            card.addSubview(mainLbl)
            card.addSubview(sizeLbl)
            card.addSubview(refreshBtn)

            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),

                iconBox.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                iconBox.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
                iconBox.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
                iconBox.widthAnchor.constraint(equalToConstant: 32),
                iconBox.heightAnchor.constraint(equalToConstant: 32),

                mainLbl.topAnchor.constraint(equalTo: iconBox.topAnchor, constant: 1),
                mainLbl.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 10),

                sizeLbl.topAnchor.constraint(equalTo: mainLbl.bottomAnchor, constant: 1),
                sizeLbl.leadingAnchor.constraint(equalTo: mainLbl.leadingAnchor),

                refreshBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
                refreshBtn.centerYAnchor.constraint(equalTo: card.centerYAnchor),
                refreshBtn.widthAnchor.constraint(equalToConstant: 24),
                refreshBtn.heightAnchor.constraint(equalToConstant: 24)
            ])
        }
    }

    // MARK: - Bottom Dock

    private func rebuildDock(palette p: ThemePalette) {
        dockStack.arrangedSubviews.forEach {
            dockStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        for sec in NavSection.allCases {
            let selected = store.activeSection == sec
            let tab = ClickableRowView()
            tab.wantsLayer = true
            tab.layer?.cornerRadius = 8
            tab.layer?.backgroundColor = selected ? p.accentSoft.cgColor : NSColor.clear.cgColor
            tab.toolTip = sec.label
            tab.onClick = { [weak self] in
                self?.store.selectSection(sec)
            }

            let iv = NSImageView(image: NSImage(systemSymbolName: sec.symbolName, accessibilityDescription: sec.label)!)
            iv.contentTintColor = selected ? p.accent : p.textSecondary
            iv.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13.5, weight: selected ? .semibold : .regular)
            iv.translatesAutoresizingMaskIntoConstraints = false

            let shortLabel = sec == .locations ? "Explorar" : sec.label
            let lbl = NSTextField(labelWithString: shortLabel)
            lbl.font = .systemFont(ofSize: 9.5, weight: selected ? .semibold : .medium)
            lbl.textColor = selected ? p.accent : p.textSecondary
            lbl.alignment = .center
            lbl.lineBreakMode = .byTruncatingTail
            lbl.translatesAutoresizingMaskIntoConstraints = false

            tab.addSubview(iv)
            tab.addSubview(lbl)
            NSLayoutConstraint.activate([
                iv.topAnchor.constraint(equalTo: tab.topAnchor, constant: 6),
                iv.centerXAnchor.constraint(equalTo: tab.centerXAnchor),
                lbl.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 3),
                lbl.leadingAnchor.constraint(equalTo: tab.leadingAnchor, constant: 1),
                lbl.trailingAnchor.constraint(equalTo: tab.trailingAnchor, constant: -1)
            ])
            dockStack.addArrangedSubview(tab)
        }
    }

    // MARK: - Actions

    @objc private func toggleThemeTapped() { store.toggleTheme() }
    @objc private func scanFolderTapped() { store.pickAndScanFolder(window: hostWindow) }
    @objc private func cancelScanTapped() { store.cancelScan() }
    @objc private func refreshDrivesTapped() { store.refreshConnectivity(notify: true) }

    @objc private func toggleLocationExpand(_ sender: NSButton) {
        let id = Int64(sender.tag)
        if expandedLocations.contains(id) {
            expandedLocations.remove(id)
        } else {
            expandedLocations.insert(id)
        }
        refresh()
    }

    @objc private func toggleFolderExpand(_ sender: FolderToggleButton) {
        if expandedFolders.contains(sender.folderPath) {
            expandedFolders.remove(sender.folderPath)
        } else {
            expandedFolders.insert(sender.folderPath)
        }
        refresh()
    }

    @objc private func showLocationMenu(_ sender: LocationMenuButton) {
        let menu = buildLocationContextMenu(for: sender.location)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func menuPlayLocation(_ sender: NSMenuItem) {
        guard let loc = sender.representedObject as? ScannedLocation else { return }
        store.selectLocation(loc)
        onPlayFolder?(loc.id, loc.rootPath, loc.name)
    }

    @objc private func menuPlayFolderNode(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FolderNode else { return }
        store.selectFolder(locationId: node.locationId, folderPath: node.path)
        onPlayFolder?(node.locationId, node.path, node.name)
    }

    @objc private func menuProbeLocation(_ sender: NSMenuItem) {
        guard let loc = sender.representedObject as? ScannedLocation else { return }
        store.probeFolderRecursively(locationId: loc.id, folderPath: loc.rootPath, label: loc.name)
    }

    @objc private func menuProbeFolderNode(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FolderNode else { return }
        store.probeFolderRecursively(locationId: node.locationId, folderPath: node.path, label: node.name)
    }

    @objc private func menuRescan(_ sender: NSMenuItem) {
        guard let loc = sender.representedObject as? ScannedLocation else { return }
        store.scanFolder(path: loc.rootPath, customName: loc.name)
    }

    @objc private func menuRevealLocation(_ sender: NSMenuItem) {
        guard let loc = sender.representedObject as? ScannedLocation else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: loc.rootPath)
    }

    @objc private func menuRevealFolderNode(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? FolderNode else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: node.path)
    }

    @objc private func menuProperties(_ sender: NSMenuItem) {
        guard let loc = sender.representedObject as? ScannedLocation else { return }
        onShowProperties?(loc)
    }

    @objc private func menuRemove(_ sender: NSMenuItem) {
        guard let loc = sender.representedObject as? ScannedLocation else { return }
        let alert = NSAlert()
        alert.messageText = "Desvincular ubicación"
        alert.informativeText = "¿Quieres quitar \"\(loc.name)\" de VideoSpaces? Los archivos en tu disco no serán eliminados."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Desvincular")
        alert.addButton(withTitle: "Cancelar")
        if alert.runModal() == .alertFirstButtonReturn {
            store.removeLocation(loc)
        }
    }
}

// MARK: - Helper Controls

final class FlippedTreeCanvas: NSView {
    override var isFlipped: Bool { true }
}

final class ExplorerRowView: NSView {
    override var isFlipped: Bool { true }

    private let isSelectedRow: Bool
    private let hoverBg: NSColor
    private let selectedBg: NSColor
    private var trackingArea: NSTrackingArea?

    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?

    init(frame: NSRect, isSelected: Bool, hoverBg: NSColor, selectedBg: NSColor) {
        self.isSelectedRow = isSelected
        self.hoverBg = hoverBg
        self.selectedBg = selectedBg
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = isSelected ? selectedBg.cgColor : NSColor.clear.cgColor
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
        if !isSelectedRow {
            layer?.backgroundColor = hoverBg.cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        if !isSelectedRow {
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            onClick?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }
}

final class ClickableRowView: NSView {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

final class LocationMenuButton: NSButton {
    let location: ScannedLocation
    init(location: ScannedLocation) {
        self.location = location
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class FolderToggleButton: NSButton {
    let folderPath: String
    init(path: String) {
        self.folderPath = path
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
}
