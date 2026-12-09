import Cocoa

/// Reusable video card supporting Hover Scrubbing across cached keyframes,
/// duration/resolution/format overlay badges, favorite heart, and context menu.
final class VideoCardView: NSView {
    private static let imageCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 400
        return c
    }()

    let video: VideoItem
    let palette: ThemePalette
    let hoverScrubbingEnabled: Bool
    let immersiveGallery: Bool
    let selectionMode: Bool
    let isSelected: Bool

    var onLongPress: (() -> Void)?
    var onToggleSelect: (() -> Void)?
    private var longPressTimer: Timer?
    private var longPressFired = false
    private let selectBadge = NSView()

    var onOpen: (() -> Void)?
    var onOpenNative: (() -> Void)?
    var onToggleFavorite: (() -> Void)?
    var onEditTags: (() -> Void)?
    var onProbeVideo: (() -> Void)?
    var onProbeFolder: (() -> Void)?
    var onRevealInFinder: (() -> Void)?

    private var isHovered = false
    private var scrubRatio: CGFloat?
    private var trackingArea: NSTrackingArea?

    private let thumbView = NSImageView()
    private let placeholderIcon = NSImageView()
    private let scrubTrack = NSView()
    private let scrubFill = NSView()
    private let playOverlay = NSView()
    private let favButton = NSButton()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")

    init(
        video: VideoItem,
        palette: ThemePalette,
        hoverScrubbingEnabled: Bool,
        immersiveGallery: Bool = false,
        selectionMode: Bool = false,
        isSelected: Bool = false
    ) {
        self.video = video
        self.palette = palette
        self.hoverScrubbingEnabled = hoverScrubbingEnabled
        self.immersiveGallery = immersiveGallery
        self.selectionMode = selectionMode
        self.isSelected = isSelected
        super.init(frame: .zero)
        wantsLayer = true
        setupUI()
        loadActiveThumbnail()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        layer?.cornerRadius = immersiveGallery ? 6 : 11
        layer?.masksToBounds = true
        layer?.backgroundColor = palette.canvasBg.cgColor
        layer?.borderWidth = isSelected ? 2.5 : 1.0
        layer?.borderColor = isSelected ? palette.accent.cgColor : palette.border.cgColor

        let thumbContainer = NSView()
        thumbContainer.wantsLayer = true
        thumbContainer.layer?.backgroundColor = palette.sidebarBg.cgColor
        thumbContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(thumbContainer)

        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        thumbContainer.addSubview(thumbView)

        placeholderIcon.image = NSImage(systemSymbolName: "film", accessibilityDescription: nil)
        placeholderIcon.contentTintColor = palette.textSecondary.withAlphaComponent(0.45)
        placeholderIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 30, weight: .regular)
        placeholderIcon.translatesAutoresizingMaskIntoConstraints = false
        thumbContainer.addSubview(placeholderIcon)

        // Top-left badges (Resolution + Format)
        let badgeStack = NSStackView()
        badgeStack.orientation = .horizontal
        badgeStack.spacing = 4
        badgeStack.translatesAutoresizingMaskIntoConstraints = false
        if !video.resolutionBadge.isEmpty {
            let is4K = video.resolutionBadge == "4K" || video.resolutionBadge == "8K"
            badgeStack.addArrangedSubview(makeBadge(
                video.resolutionBadge,
                bg: is4K ? palette.accent.withAlphaComponent(0.92) : NSColor.black.withAlphaComponent(0.72)
            ))
        }
        badgeStack.addArrangedSubview(makeBadge(
            video.formatBadge,
            bg: NSColor.black.withAlphaComponent(0.72)
        ))
        if video.hasSubtitles {
            let ccBadge = makeBadge("CC", bg: palette.accent.withAlphaComponent(0.92))
            ccBadge.toolTip = "Subtítulos disponibles (\(video.subtitlePaths.count))"
            badgeStack.addArrangedSubview(ccBadge)
        }
        thumbContainer.addSubview(badgeStack)

        // Top-right favorite button
        favButton.bezelStyle = .regularSquare
        favButton.isBordered = false
        favButton.wantsLayer = true
        favButton.layer?.cornerRadius = 13
        favButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        let heartSymbol = video.isFavorite ? "heart.fill" : "heart"
        favButton.image = NSImage(systemSymbolName: heartSymbol, accessibilityDescription: "Favorito")
        favButton.contentTintColor = video.isFavorite ? NSColor(hex: 0xFF4D6D) : .white
        favButton.target = self
        favButton.action = #selector(favTapped)
        favButton.isHidden = selectionMode || !video.isFavorite
        favButton.translatesAutoresizingMaskIntoConstraints = false
        thumbContainer.addSubview(favButton)

        // Selection tint + checkbox circle (top-right) shown in selection mode
        if isSelected {
            let tint = NSView()
            tint.wantsLayer = true
            tint.layer?.backgroundColor = palette.accent.withAlphaComponent(0.16).cgColor
            tint.translatesAutoresizingMaskIntoConstraints = false
            thumbContainer.addSubview(tint)
            NSLayoutConstraint.activate([
                tint.topAnchor.constraint(equalTo: thumbContainer.topAnchor),
                tint.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor),
                tint.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor),
                tint.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor)
            ])
        }
        selectBadge.wantsLayer = true
        selectBadge.layer?.cornerRadius = 12
        selectBadge.layer?.borderWidth = 2
        selectBadge.layer?.borderColor = NSColor.white.cgColor
        selectBadge.layer?.backgroundColor = isSelected
            ? palette.accent.cgColor
            : NSColor.black.withAlphaComponent(0.4).cgColor
        selectBadge.isHidden = !selectionMode
        selectBadge.translatesAutoresizingMaskIntoConstraints = false
        if isSelected {
            let check = NSImageView(image: NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)!)
            check.contentTintColor = .white
            check.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
            check.translatesAutoresizingMaskIntoConstraints = false
            selectBadge.addSubview(check)
            NSLayoutConstraint.activate([
                check.centerXAnchor.constraint(equalTo: selectBadge.centerXAnchor),
                check.centerYAnchor.constraint(equalTo: selectBadge.centerYAnchor)
            ])
        }
        thumbContainer.addSubview(selectBadge)
        NSLayoutConstraint.activate([
            selectBadge.topAnchor.constraint(equalTo: thumbContainer.topAnchor, constant: 7),
            selectBadge.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor, constant: -7),
            selectBadge.widthAnchor.constraint(equalToConstant: 24),
            selectBadge.heightAnchor.constraint(equalToConstant: 24)
        ])

        // Center play indicator on hover
        playOverlay.wantsLayer = true
        playOverlay.layer?.cornerRadius = 20
        playOverlay.layer?.backgroundColor = palette.accent.withAlphaComponent(0.92).cgColor
        playOverlay.isHidden = true
        playOverlay.translatesAutoresizingMaskIntoConstraints = false
        let playGlyph = NSImageView(image: NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)!)
        playGlyph.contentTintColor = .white
        playGlyph.translatesAutoresizingMaskIntoConstraints = false
        playOverlay.addSubview(playGlyph)
        NSLayoutConstraint.activate([
            playGlyph.centerXAnchor.constraint(equalTo: playOverlay.centerXAnchor, constant: 1),
            playGlyph.centerYAnchor.constraint(equalTo: playOverlay.centerYAnchor)
        ])
        thumbContainer.addSubview(playOverlay)

        // Bottom-right duration badge
        let durationBadge = makeBadge(video.formattedDuration, bg: NSColor.black.withAlphaComponent(0.78))
        thumbContainer.addSubview(durationBadge)

        // Hover scrubbing bar along bottom edge
        scrubTrack.wantsLayer = true
        scrubTrack.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        scrubTrack.isHidden = true
        scrubTrack.translatesAutoresizingMaskIntoConstraints = false
        scrubFill.wantsLayer = true
        scrubFill.layer?.backgroundColor = palette.accent.cgColor
        scrubTrack.addSubview(scrubFill)
        thumbContainer.addSubview(scrubTrack)

        NSLayoutConstraint.activate([
            thumbView.topAnchor.constraint(equalTo: thumbContainer.topAnchor),
            thumbView.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor),
            thumbView.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor),
            thumbView.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor),

            placeholderIcon.centerXAnchor.constraint(equalTo: thumbContainer.centerXAnchor),
            placeholderIcon.centerYAnchor.constraint(equalTo: thumbContainer.centerYAnchor),

            badgeStack.topAnchor.constraint(equalTo: thumbContainer.topAnchor, constant: 8),
            badgeStack.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor, constant: 8),

            favButton.topAnchor.constraint(equalTo: thumbContainer.topAnchor, constant: 7),
            favButton.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor, constant: -7),
            favButton.widthAnchor.constraint(equalToConstant: 26),
            favButton.heightAnchor.constraint(equalToConstant: 26),

            playOverlay.centerXAnchor.constraint(equalTo: thumbContainer.centerXAnchor),
            playOverlay.centerYAnchor.constraint(equalTo: thumbContainer.centerYAnchor),
            playOverlay.widthAnchor.constraint(equalToConstant: 40),
            playOverlay.heightAnchor.constraint(equalToConstant: 40),

            durationBadge.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor, constant: -8),
            durationBadge.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: -8),

            scrubTrack.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor),
            scrubTrack.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor),
            scrubTrack.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor),
            scrubTrack.heightAnchor.constraint(equalToConstant: 3.5)
        ])

        if immersiveGallery {
            let overlayName = NSTextField(labelWithString: video.fileName)
            overlayName.font = .systemFont(ofSize: 12, weight: .semibold)
            overlayName.textColor = .white
            overlayName.lineBreakMode = .byTruncatingTail
            overlayName.translatesAutoresizingMaskIntoConstraints = false
            thumbContainer.addSubview(overlayName)

            NSLayoutConstraint.activate([
                thumbContainer.topAnchor.constraint(equalTo: topAnchor),
                thumbContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
                thumbContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
                thumbContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

                overlayName.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor, constant: 8),
                overlayName.trailingAnchor.constraint(lessThanOrEqualTo: durationBadge.leadingAnchor, constant: -8),
                overlayName.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: -8)
            ])
        } else {
            titleLabel.stringValue = video.fileName
            titleLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
            titleLabel.textColor = palette.textPrimary
            titleLabel.lineBreakMode = .byTruncatingTail
            titleLabel.translatesAutoresizingMaskIntoConstraints = false
            addSubview(titleLabel)

            let subParts = [video.formattedSize, video.codec].compactMap { $0 }.filter { !$0.isEmpty }
            subtitleLabel.stringValue = subParts.joined(separator: " • ")
            subtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)
            subtitleLabel.textColor = palette.textSecondary
            subtitleLabel.lineBreakMode = .byTruncatingTail
            subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subtitleLabel)

            NSLayoutConstraint.activate([
                thumbContainer.topAnchor.constraint(equalTo: topAnchor),
                thumbContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
                thumbContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
                thumbContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -48),

                titleLabel.topAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: 7),
                titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),

                subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
                subtitleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                subtitleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
            ])
        }
    }

    private func makeBadge(_ text: String, bg: NSColor) -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 5
        box.layer?.backgroundColor = bg.cgColor
        box.translatesAutoresizingMaskIntoConstraints = false

        let lbl = NSTextField(labelWithString: text)
        lbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        lbl.textColor = .white
        lbl.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.topAnchor.constraint(equalTo: box.topAnchor, constant: 2),
            lbl.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -2),
            lbl.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 6),
            lbl.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6)
        ])
        return box
    }

    static func cachedImage(at path: String) -> NSImage? {
        let key = path as NSString
        if let cached = imageCache.object(forKey: key) {
            return cached
        }
        guard FileManager.default.fileExists(atPath: path),
              let img = NSImage(contentsOfFile: path) else { return nil }
        imageCache.setObject(img, forKey: key)
        return img
    }

    private func loadImage(at path: String) -> NSImage? {
        Self.cachedImage(at: path)
    }

    private func loadActiveThumbnail() {
        var chosenPath: String?
        if isHovered, hoverScrubbingEnabled, let ratio = scrubRatio, !video.previewPaths.isEmpty {
            let idx = min(video.previewPaths.count - 1, max(0, Int(ratio * CGFloat(video.previewPaths.count))))
            chosenPath = video.previewPaths[idx]
        } else {
            chosenPath = video.thumbnailPath
        }

        if let p = chosenPath, let img = loadImage(at: p) {
            thumbView.image = img
            placeholderIcon.isHidden = true
        } else {
            thumbView.image = nil
            placeholderIcon.isHidden = false
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        if !isSelected {
            layer?.borderColor = palette.accent.cgColor
            layer?.borderWidth = 1.4
        }
        if !selectionMode {
            favButton.isHidden = false
            playOverlay.isHidden = false
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard hoverScrubbingEnabled, !video.previewPaths.isEmpty, bounds.width > 10 else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let ratio = max(0, min(0.999, pt.x / bounds.width))
        scrubRatio = ratio
        scrubTrack.isHidden = false
        scrubFill.frame = NSRect(x: 0, y: 0, width: bounds.width * max(0.04, ratio), height: 3.5)
        playOverlay.isHidden = true
        loadActiveThumbnail()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        scrubRatio = nil
        layer?.borderColor = isSelected ? palette.accent.cgColor : palette.border.cgColor
        layer?.borderWidth = isSelected ? 2.5 : 1.0
        favButton.isHidden = selectionMode || !video.isFavorite
        playOverlay.isHidden = true
        scrubTrack.isHidden = true
        loadActiveThumbnail()
    }

    override func mouseDown(with event: NSEvent) {
        longPressFired = false
        longPressTimer?.invalidate()
        guard !selectionMode else { return }
        // Press and hold on a card enters checkbox selection mode.
        let timer = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.longPressFired = true
            self.onLongPress?()
        }
        RunLoop.main.add(timer, forMode: .common)
        longPressTimer = timer
    }

    override func mouseUp(with event: NSEvent) {
        longPressTimer?.invalidate()
        longPressTimer = nil
        if longPressFired { return }
        if selectionMode {
            onToggleSelect?()
            return
        }
        if immersiveGallery {
            if event.clickCount == 1 { onOpen?() }
        } else if event.clickCount == 2 {
            onOpen?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let playItem = NSMenuItem(title: "Reproducir", action: #selector(menuPlay), keyEquivalent: "")
        playItem.target = self
        menu.addItem(playItem)

        let nativeItem = NSMenuItem(title: "Abrir en reproductor del sistema", action: #selector(menuOpenNative), keyEquivalent: "")
        nativeItem.target = self
        menu.addItem(nativeItem)

        let favTitle = video.isFavorite ? "Quitar de favoritos" : "Añadir a favoritos"
        let favItem = NSMenuItem(title: favTitle, action: #selector(favTapped), keyEquivalent: "")
        favItem.target = self
        menu.addItem(favItem)

        let tagsItem = NSMenuItem(title: "Asignar etiquetas...", action: #selector(menuTags), keyEquivalent: "")
        tagsItem.target = self
        menu.addItem(tagsItem)

        menu.addItem(.separator())

        let probeVideoItem = NSMenuItem(title: "Calcular miniatura y metadatos", action: #selector(menuProbeVideo), keyEquivalent: "")
        probeVideoItem.target = self
        menu.addItem(probeVideoItem)

        let probeFolderItem = NSMenuItem(title: "Calcular miniaturas de esta carpeta", action: #selector(menuProbeFolder), keyEquivalent: "")
        probeFolderItem.target = self
        menu.addItem(probeFolderItem)

        menu.addItem(.separator())

        let revealItem = NSMenuItem(title: "Mostrar en Finder", action: #selector(menuReveal), keyEquivalent: "")
        revealItem.target = self
        menu.addItem(revealItem)
        return menu
    }

    @objc private func favTapped() { onToggleFavorite?() }
    @objc private func menuPlay() { onOpen?() }
    @objc private func menuProbeVideo() { onProbeVideo?() }
    @objc private func menuProbeFolder() { onProbeFolder?() }
    @objc private func menuOpenNative() { onOpenNative?() }
    @objc private func menuTags() { onEditTags?() }
    @objc private func menuReveal() { onRevealInFinder?() }
}
