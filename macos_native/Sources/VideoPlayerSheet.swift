import AVFoundation
import Cocoa

/// Minimalist integrated video player window with Folder Playlist playback,
/// auto-advance in the chosen sort order (Name, Date, Size, Duration),
/// Prev/Next controls, collapsible Queue panel, speed controls, and PNG frame capture.
final class VideoPlayerWindowController: NSWindowController, NSWindowDelegate {
    /// Called once when the window closes so the owner can release this controller.
    var onClosed: (() -> Void)?
    private var isShutDown = false
    private let playlist: [VideoItem]
    private var currentIndex: Int
    private let sortOrderLabel: String
    private let store: LibraryStore

    private let player = AVPlayer()
    private let playerLayerView = PlayerLayerHostView()

    private let titleLbl = NSTextField(labelWithString: "")
    private let metaLbl = NSTextField(labelWithString: "")
    private let prevBtn = NSButton()
    private let playBtn = NSButton()
    private let nextBtn = NSButton()
    private let slider = NSSlider()
    private let currentTimeLbl = NSTextField(labelWithString: "00:00")
    private let totalTimeLbl = NSTextField(labelWithString: "--:--")
    private let volumeSlider = NSSlider()
    private let speedBtn = NSPopUpButton()
    private let favBtn = NSButton()
    private let autoCloseBtn = NSButton()
    private let autoNextBtn = NSButton()
    private let queueToggleBtn = NSButton()
    private let subtitlesBtn = NSButton()
    private let captureStatusLbl = NSTextField(labelWithString: "")
    private let subtitleOverlayBox = NSView()
    private let subtitleOverlayLbl = NSTextField(wrappingLabelWithString: "")

    private let queuePane = NSView()
    private let queueScroll = NSScrollView()
    private let queueCanvas = FlippedQueueCanvas()
    private var queueWidthConstraint: NSLayoutConstraint!

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var currentRate: Float = 1.0
    private var isPlaying = false
    private var autoAdvanceEnabled = true
    private var showQueuePanel: Bool
    private var availableSubtitlePaths: [String] = []
    private var activeSubtitleIndex: Int = 0
    private var subtitleCues: [SubtitleCue] = []
    private var subtitlesEnabled: Bool = true

    private let speeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    private var currentVideo: VideoItem {
        playlist[currentIndex]
    }

    init(
        playlist: [VideoItem],
        startIndex: Int,
        sortOrderLabel: String,
        store: LibraryStore,
        showQueueByDefault: Bool = false
    ) {
        self.playlist = playlist
        self.currentIndex = max(0, min(playlist.count - 1, startIndex))
        self.sortOrderLabel = sortOrderLabel
        self.store = store
        self.showQueuePanel = showQueueByDefault && playlist.count > 1

        let initialW: CGFloat = (showQueueByDefault && playlist.count > 1) ? 1200 : 1024
        let win = PlayerKeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: initialW, height: 690),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = playlist[max(0, min(playlist.count - 1, startIndex))].fileName
        win.minSize = NSSize(width: 720, height: 480)
        win.backgroundColor = NSColor(hex: 0x0A0C10)
        win.center()

        super.init(window: win)
        win.delegate = self
        win.isReleasedWhenClosed = false

        win.onSpacePressed = { [weak self] in self?.togglePlayPause() }
        win.onEscapePressed = { [weak self] in self?.close() }
        win.onArrowLeft = { [weak self] in self?.seekRelative(-10) }
        win.onArrowRight = { [weak self] in self?.seekRelative(10) }
        win.onNextTrack = { [weak self] in self?.playNext() }
        win.onPrevTrack = { [weak self] in self?.playPrevious() }

        setupUI()
        attachObservers()
        loadVideo(at: self.currentIndex, autoPlay: true)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        shutdown()
    }

    /// Fully stops playback and releases all observers. Safe to call multiple times.
    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        autoAdvanceEnabled = false
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
    }

    func windowWillClose(_ notification: Notification) {
        shutdown()
        let cb = onClosed
        onClosed = nil
        cb?()
    }

    private func setupUI() {
        guard let root = window?.contentView else { return }
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(hex: 0x0A0C10).cgColor

        // Top Bar
        let topBar = NSView()
        topBar.wantsLayer = true
        topBar.layer?.backgroundColor = NSColor(hex: 0x111318).cgColor
        topBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(topBar)

        titleLbl.font = .systemFont(ofSize: 13.5, weight: .semibold)
        titleLbl.textColor = .white
        titleLbl.lineBreakMode = .byTruncatingMiddle
        titleLbl.translatesAutoresizingMaskIntoConstraints = false

        metaLbl.font = .systemFont(ofSize: 11)
        metaLbl.textColor = NSColor(hex: 0x9CA3AF)
        metaLbl.translatesAutoresizingMaskIntoConstraints = false

        autoCloseBtn.isBordered = false
        autoCloseBtn.wantsLayer = true
        autoCloseBtn.layer?.cornerRadius = 6
        autoCloseBtn.target = self
        autoCloseBtn.action = #selector(toggleAutoClose)
        autoCloseBtn.translatesAutoresizingMaskIntoConstraints = false

        autoNextBtn.isBordered = false
        autoNextBtn.wantsLayer = true
        autoNextBtn.layer?.cornerRadius = 6
        autoNextBtn.target = self
        autoNextBtn.action = #selector(toggleAutoNext)
        autoNextBtn.toolTip = "Reproducir automáticamente el siguiente video de la carpeta"
        autoNextBtn.isHidden = playlist.count <= 1
        autoNextBtn.translatesAutoresizingMaskIntoConstraints = false

        queueToggleBtn.isBordered = false
        queueToggleBtn.wantsLayer = true
        queueToggleBtn.layer?.cornerRadius = 6
        queueToggleBtn.target = self
        queueToggleBtn.action = #selector(toggleQueuePanel)
        queueToggleBtn.toolTip = "Mostrar/ocultar cola de carpeta"
        queueToggleBtn.isHidden = playlist.count <= 1
        queueToggleBtn.translatesAutoresizingMaskIntoConstraints = false

        favBtn.isBordered = false
        favBtn.target = self
        favBtn.action = #selector(toggleFavorite)
        favBtn.translatesAutoresizingMaskIntoConstraints = false

        let nativeBtn = NSButton(title: "Reproductor nativo", target: self, action: #selector(openNative))
        nativeBtn.bezelStyle = .rounded
        nativeBtn.font = .systemFont(ofSize: 11.5, weight: .medium)
        nativeBtn.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(titleLbl)
        topBar.addSubview(metaLbl)
        topBar.addSubview(autoCloseBtn)
        topBar.addSubview(autoNextBtn)
        topBar.addSubview(queueToggleBtn)
        topBar.addSubview(favBtn)
        topBar.addSubview(nativeBtn)

        // Video Canvas
        playerLayerView.player = player
        playerLayerView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(playerLayerView)

        // Subtitle Overlay
        subtitleOverlayBox.wantsLayer = true
        subtitleOverlayBox.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.76).cgColor
        subtitleOverlayBox.layer?.cornerRadius = 8
        subtitleOverlayBox.isHidden = true
        subtitleOverlayBox.translatesAutoresizingMaskIntoConstraints = false

        subtitleOverlayLbl.font = .systemFont(ofSize: 16, weight: .semibold)
        subtitleOverlayLbl.textColor = .white
        subtitleOverlayLbl.alignment = .center
        subtitleOverlayLbl.maximumNumberOfLines = 4
        subtitleOverlayLbl.translatesAutoresizingMaskIntoConstraints = false
        subtitleOverlayBox.addSubview(subtitleOverlayLbl)
        playerLayerView.addSubview(subtitleOverlayBox)

        NSLayoutConstraint.activate([
            subtitleOverlayLbl.topAnchor.constraint(equalTo: subtitleOverlayBox.topAnchor, constant: 7),
            subtitleOverlayLbl.bottomAnchor.constraint(equalTo: subtitleOverlayBox.bottomAnchor, constant: -7),
            subtitleOverlayLbl.leadingAnchor.constraint(equalTo: subtitleOverlayBox.leadingAnchor, constant: 14),
            subtitleOverlayLbl.trailingAnchor.constraint(equalTo: subtitleOverlayBox.trailingAnchor, constant: -14),

            subtitleOverlayBox.centerXAnchor.constraint(equalTo: playerLayerView.centerXAnchor),
            subtitleOverlayBox.bottomAnchor.constraint(equalTo: playerLayerView.bottomAnchor, constant: -22),
            subtitleOverlayBox.widthAnchor.constraint(lessThanOrEqualTo: playerLayerView.widthAnchor, constant: -64)
        ])

        // Right Collapsible Playlist Queue Panel
        queuePane.wantsLayer = true
        queuePane.layer?.backgroundColor = NSColor(hex: 0x13161C).cgColor
        queuePane.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(queuePane)

        let qBorder = NSView()
        qBorder.wantsLayer = true
        qBorder.layer?.backgroundColor = NSColor(hex: 0x262B34).cgColor
        qBorder.translatesAutoresizingMaskIntoConstraints = false
        queuePane.addSubview(qBorder)

        let qHeader = NSTextField(labelWithString: "COLA DE CARPETA (\(playlist.count))")
        qHeader.font = .systemFont(ofSize: 10.5, weight: .bold)
        qHeader.textColor = NSColor(hex: 0x9CA3AF)
        qHeader.translatesAutoresizingMaskIntoConstraints = false
        queuePane.addSubview(qHeader)

        let qSort = NSTextField(labelWithString: "Orden: \(sortOrderLabel)")
        qSort.font = .systemFont(ofSize: 11, weight: .medium)
        qSort.textColor = ThemePalette.light.accent
        qSort.translatesAutoresizingMaskIntoConstraints = false
        queuePane.addSubview(qSort)

        queueScroll.drawsBackground = false
        queueScroll.hasVerticalScroller = true
        queueScroll.autohidesScrollers = true
        queueScroll.borderType = .noBorder
        queueScroll.documentView = queueCanvas
        queueScroll.translatesAutoresizingMaskIntoConstraints = false
        queuePane.addSubview(queueScroll)

        queueWidthConstraint = queuePane.widthAnchor.constraint(equalToConstant: showQueuePanel ? 290 : 0)
        queuePane.isHidden = !showQueuePanel

        // Bottom Controls Bar
        let bottomBar = NSView()
        bottomBar.wantsLayer = true
        bottomBar.layer?.backgroundColor = NSColor(hex: 0x111318).cgColor
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(bottomBar)

        currentTimeLbl.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        currentTimeLbl.textColor = NSColor(hex: 0xD1D5DB)
        currentTimeLbl.translatesAutoresizingMaskIntoConstraints = false

        totalTimeLbl.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        totalTimeLbl.textColor = NSColor(hex: 0x9CA3AF)
        totalTimeLbl.translatesAutoresizingMaskIntoConstraints = false

        slider.minValue = 0
        slider.maxValue = 1
        slider.doubleValue = 0
        slider.target = self
        slider.action = #selector(sliderChanged(_:))
        slider.translatesAutoresizingMaskIntoConstraints = false

        prevBtn.isBordered = false
        prevBtn.image = NSImage(systemSymbolName: "backward.end.fill", accessibilityDescription: "Video anterior")
        prevBtn.toolTip = "Video anterior (P)"
        prevBtn.target = self
        prevBtn.action = #selector(prevTapped)
        prevBtn.isHidden = playlist.count <= 1
        prevBtn.translatesAutoresizingMaskIntoConstraints = false

        let back10 = NSButton()
        back10.isBordered = false
        back10.image = NSImage(systemSymbolName: "gobackward.10", accessibilityDescription: "-10s")
        back10.contentTintColor = .white
        back10.target = self
        back10.action = #selector(skipBack10)
        back10.translatesAutoresizingMaskIntoConstraints = false

        playBtn.isBordered = false
        playBtn.wantsLayer = true
        playBtn.layer?.cornerRadius = 18
        playBtn.layer?.backgroundColor = ThemePalette.light.accent.cgColor
        playBtn.contentTintColor = .white
        playBtn.target = self
        playBtn.action = #selector(togglePlayPause)
        playBtn.translatesAutoresizingMaskIntoConstraints = false

        let fwd10 = NSButton()
        fwd10.isBordered = false
        fwd10.image = NSImage(systemSymbolName: "goforward.10", accessibilityDescription: "+10s")
        fwd10.contentTintColor = .white
        fwd10.target = self
        fwd10.action = #selector(skipFwd10)
        fwd10.translatesAutoresizingMaskIntoConstraints = false

        nextBtn.isBordered = false
        nextBtn.image = NSImage(systemSymbolName: "forward.end.fill", accessibilityDescription: "Siguiente video")
        nextBtn.toolTip = "Siguiente video (N)"
        nextBtn.target = self
        nextBtn.action = #selector(nextTapped)
        nextBtn.isHidden = playlist.count <= 1
        nextBtn.translatesAutoresizingMaskIntoConstraints = false

        let volIcon = NSImageView(image: NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: nil)!)
        volIcon.contentTintColor = NSColor(hex: 0xD1D5DB)
        volIcon.translatesAutoresizingMaskIntoConstraints = false

        volumeSlider.minValue = 0
        volumeSlider.maxValue = 1
        volumeSlider.doubleValue = 1
        volumeSlider.target = self
        volumeSlider.action = #selector(volumeChanged(_:))
        volumeSlider.translatesAutoresizingMaskIntoConstraints = false

        speedBtn.pullsDown = false
        speedBtn.addItems(withTitles: speeds.map { "\($0)x" })
        speedBtn.selectItem(at: 2)
        speedBtn.target = self
        speedBtn.action = #selector(speedChanged(_:))
        speedBtn.translatesAutoresizingMaskIntoConstraints = false

        let captureBtn = NSButton(title: "Capturar fotograma", target: self, action: #selector(captureFrame))
        captureBtn.bezelStyle = .rounded
        captureBtn.image = NSImage(systemSymbolName: "camera", accessibilityDescription: nil)
        captureBtn.imagePosition = .imageLeading
        captureBtn.font = .systemFont(ofSize: 12, weight: .medium)
        captureBtn.translatesAutoresizingMaskIntoConstraints = false

        captureStatusLbl.font = .systemFont(ofSize: 11, weight: .medium)
        captureStatusLbl.textColor = ThemePalette.light.accent
        captureStatusLbl.translatesAutoresizingMaskIntoConstraints = false

        subtitlesBtn.isBordered = false
        subtitlesBtn.wantsLayer = true
        subtitlesBtn.layer?.cornerRadius = 6
        subtitlesBtn.target = self
        subtitlesBtn.action = #selector(toggleSubtitles)
        subtitlesBtn.isHidden = true
        subtitlesBtn.translatesAutoresizingMaskIntoConstraints = false

        bottomBar.addSubview(currentTimeLbl)
        bottomBar.addSubview(slider)
        bottomBar.addSubview(totalTimeLbl)
        bottomBar.addSubview(prevBtn)
        bottomBar.addSubview(back10)
        bottomBar.addSubview(playBtn)
        bottomBar.addSubview(fwd10)
        bottomBar.addSubview(nextBtn)
        bottomBar.addSubview(volIcon)
        bottomBar.addSubview(volumeSlider)
        bottomBar.addSubview(captureStatusLbl)
        bottomBar.addSubview(subtitlesBtn)
        bottomBar.addSubview(speedBtn)
        bottomBar.addSubview(captureBtn)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: root.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 52),

            titleLbl.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 9),
            titleLbl.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            titleLbl.trailingAnchor.constraint(lessThanOrEqualTo: autoCloseBtn.leadingAnchor, constant: -12),

            metaLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 2),
            metaLbl.leadingAnchor.constraint(equalTo: titleLbl.leadingAnchor),

            nativeBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            nativeBtn.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),

            favBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            favBtn.trailingAnchor.constraint(equalTo: nativeBtn.leadingAnchor, constant: -8),
            favBtn.widthAnchor.constraint(equalToConstant: 28),
            favBtn.heightAnchor.constraint(equalToConstant: 28),

            queueToggleBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            queueToggleBtn.trailingAnchor.constraint(equalTo: favBtn.leadingAnchor, constant: -8),
            queueToggleBtn.heightAnchor.constraint(equalToConstant: 26),

            autoNextBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            autoNextBtn.trailingAnchor.constraint(equalTo: queueToggleBtn.leadingAnchor, constant: -8),
            autoNextBtn.heightAnchor.constraint(equalToConstant: 26),

            autoCloseBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            autoCloseBtn.trailingAnchor.constraint(
                equalTo: playlist.count > 1 ? autoNextBtn.leadingAnchor : favBtn.leadingAnchor,
                constant: -8
            ),
            autoCloseBtn.heightAnchor.constraint(equalToConstant: 26),

            playerLayerView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            playerLayerView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            playerLayerView.trailingAnchor.constraint(equalTo: queuePane.leadingAnchor),
            playerLayerView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            queuePane.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            queuePane.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            queuePane.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            queueWidthConstraint,

            qBorder.topAnchor.constraint(equalTo: queuePane.topAnchor),
            qBorder.bottomAnchor.constraint(equalTo: queuePane.bottomAnchor),
            qBorder.leadingAnchor.constraint(equalTo: queuePane.leadingAnchor),
            qBorder.widthAnchor.constraint(equalToConstant: 1),

            qHeader.topAnchor.constraint(equalTo: queuePane.topAnchor, constant: 12),
            qHeader.leadingAnchor.constraint(equalTo: queuePane.leadingAnchor, constant: 12),

            qSort.topAnchor.constraint(equalTo: qHeader.bottomAnchor, constant: 2),
            qSort.leadingAnchor.constraint(equalTo: queuePane.leadingAnchor, constant: 12),

            queueScroll.topAnchor.constraint(equalTo: qSort.bottomAnchor, constant: 8),
            queueScroll.leadingAnchor.constraint(equalTo: queuePane.leadingAnchor, constant: 1),
            queueScroll.trailingAnchor.constraint(equalTo: queuePane.trailingAnchor),
            queueScroll.bottomAnchor.constraint(equalTo: queuePane.bottomAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 86),

            currentTimeLbl.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 12),
            currentTimeLbl.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            currentTimeLbl.widthAnchor.constraint(equalToConstant: 52),

            totalTimeLbl.centerYAnchor.constraint(equalTo: currentTimeLbl.centerYAnchor),
            totalTimeLbl.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),
            totalTimeLbl.widthAnchor.constraint(equalToConstant: 52),

            slider.centerYAnchor.constraint(equalTo: currentTimeLbl.centerYAnchor),
            slider.leadingAnchor.constraint(equalTo: currentTimeLbl.trailingAnchor, constant: 8),
            slider.trailingAnchor.constraint(equalTo: totalTimeLbl.leadingAnchor, constant: -8),

            prevBtn.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -15),
            prevBtn.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            prevBtn.widthAnchor.constraint(equalToConstant: playlist.count > 1 ? 26 : 0),
            prevBtn.heightAnchor.constraint(equalToConstant: 28),

            back10.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            back10.leadingAnchor.constraint(equalTo: prevBtn.trailingAnchor, constant: playlist.count > 1 ? 6 : 0),
            back10.widthAnchor.constraint(equalToConstant: 28),
            back10.heightAnchor.constraint(equalToConstant: 28),

            playBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            playBtn.leadingAnchor.constraint(equalTo: back10.trailingAnchor, constant: 8),
            playBtn.widthAnchor.constraint(equalToConstant: 36),
            playBtn.heightAnchor.constraint(equalToConstant: 36),

            fwd10.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            fwd10.leadingAnchor.constraint(equalTo: playBtn.trailingAnchor, constant: 8),
            fwd10.widthAnchor.constraint(equalToConstant: 28),
            fwd10.heightAnchor.constraint(equalToConstant: 28),

            nextBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            nextBtn.leadingAnchor.constraint(equalTo: fwd10.trailingAnchor, constant: 6),
            nextBtn.widthAnchor.constraint(equalToConstant: playlist.count > 1 ? 26 : 0),
            nextBtn.heightAnchor.constraint(equalToConstant: 28),

            volIcon.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            volIcon.leadingAnchor.constraint(equalTo: nextBtn.trailingAnchor, constant: 16),

            volumeSlider.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            volumeSlider.leadingAnchor.constraint(equalTo: volIcon.trailingAnchor, constant: 6),
            volumeSlider.widthAnchor.constraint(equalToConstant: 86),

            captureBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            captureBtn.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),

            speedBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            speedBtn.trailingAnchor.constraint(equalTo: captureBtn.leadingAnchor, constant: -10),
            speedBtn.widthAnchor.constraint(equalToConstant: 72),

            subtitlesBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            subtitlesBtn.trailingAnchor.constraint(equalTo: speedBtn.leadingAnchor, constant: -8),
            subtitlesBtn.heightAnchor.constraint(equalToConstant: 26),

            captureStatusLbl.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            captureStatusLbl.trailingAnchor.constraint(equalTo: subtitlesBtn.leadingAnchor, constant: -10)
        ])

        updateTopToggleButtons()
    }

    private func loadVideo(at index: Int, autoPlay: Bool) {
        guard index >= 0 && index < playlist.count else { return }
        currentIndex = index
        let v = currentVideo

        window?.title = playlist.count > 1
            ? "[\(currentIndex + 1)/\(playlist.count)] \(v.fileName)"
            : v.fileName
        titleLbl.stringValue = v.fileName

        var parts: [String] = []
        if playlist.count > 1 {
            parts.append("Video \(currentIndex + 1) de \(playlist.count) • Orden: \(sortOrderLabel)")
        }
        if !v.resolutionBadge.isEmpty { parts.append(v.resolutionBadge) }
        parts.append(v.formatBadge)
        parts.append(v.formattedSize)
        metaLbl.stringValue = parts.joined(separator: " • ")

        currentTimeLbl.stringValue = "00:00"
        totalTimeLbl.stringValue = v.formattedDuration
        slider.doubleValue = 0

        let item = AVPlayerItem(url: URL(fileURLWithPath: v.filePath))
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.handleVideoFinished()
        }

        player.replaceCurrentItem(with: item)
        store.recordPlayed(v)

        if autoPlay {
            player.play()
            player.rate = currentRate
            isPlaying = true
        } else {
            player.pause()
            isPlaying = false
        }

        updatePlayIcon()
        updateFavIcon()
        updateTransportButtons()
        rebuildQueueList()
        loadSubtitlesForCurrentVideo()
    }

    private func loadSubtitlesForCurrentVideo() {
        let paths = currentVideo.subtitlePaths.isEmpty
            ? SubtitleService.findSubtitles(forVideoPath: currentVideo.filePath)
            : currentVideo.subtitlePaths
        availableSubtitlePaths = paths
        activeSubtitleIndex = 0
        subtitleCues = paths.first.map { SubtitleService.parse(filePath: $0) } ?? []
        subtitlesBtn.isHidden = paths.isEmpty
        updateSubtitlesButton()
        updateSubtitleOverlay(at: 0)
    }

    private func updateSubtitlesButton() {
        guard !availableSubtitlePaths.isEmpty else {
            subtitlesBtn.isHidden = true
            return
        }
        subtitlesBtn.isHidden = false
        let isOn = subtitlesEnabled && !subtitleCues.isEmpty
        subtitlesBtn.layer?.backgroundColor = isOn
            ? ThemePalette.light.accent.withAlphaComponent(0.24).cgColor
            : NSColor.white.withAlphaComponent(0.08).cgColor
        let activeName = (availableSubtitlePaths[activeSubtitleIndex] as NSString).lastPathComponent
        let label = availableSubtitlePaths.count > 1 && isOn
            ? "  CC (\(activeSubtitleIndex + 1)/\(availableSubtitlePaths.count))  "
            : (isOn ? "  CC: ON  " : "  CC: OFF  ")
        subtitlesBtn.toolTip = isOn
            ? "Subtítulos activos: \(activeName) (clic para cambiar/ocultar)"
            : "Subtítulos ocultos (clic para mostrar: \(activeName))"
        subtitlesBtn.attributedTitle = NSAttributedString(
            string: label,
            attributes: [
                .foregroundColor: isOn ? ThemePalette.light.accent : NSColor(hex: 0xD1D5DB),
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
            ]
        )
    }

    private func updateSubtitleOverlay(at seconds: Double) {
        guard subtitlesEnabled,
              let text = SubtitleService.activeCueText(in: subtitleCues, at: seconds),
              !text.isEmpty else {
            subtitleOverlayBox.isHidden = true
            subtitleOverlayLbl.stringValue = ""
            return
        }
        subtitleOverlayLbl.stringValue = text
        subtitleOverlayBox.isHidden = false
    }

    @objc private func toggleSubtitles() {
        guard !availableSubtitlePaths.isEmpty else { return }
        if !subtitlesEnabled {
            subtitlesEnabled = true
            activeSubtitleIndex = 0
            subtitleCues = SubtitleService.parse(filePath: availableSubtitlePaths[0])
        } else if activeSubtitleIndex + 1 < availableSubtitlePaths.count {
            activeSubtitleIndex += 1
            subtitleCues = SubtitleService.parse(filePath: availableSubtitlePaths[activeSubtitleIndex])
        } else {
            subtitlesEnabled = false
        }
        updateSubtitlesButton()
        updateSubtitleOverlay(at: CMTimeGetSeconds(player.currentTime()))
    }

    private func handleVideoFinished() {
        if autoAdvanceEnabled && currentIndex + 1 < playlist.count {
            loadVideo(at: currentIndex + 1, autoPlay: true)
        } else {
            isPlaying = false
            updatePlayIcon()
            if store.settings.closePlayerOnQueueEnd {
                close()
            }
        }
    }

    private func rebuildQueueList() {
        queueCanvas.subviews.forEach { $0.removeFromSuperview() }
        let width: CGFloat = 286
        var y: CGFloat = 4

        for (idx, item) in playlist.enumerated() {
            let active = idx == currentIndex
            let row = ClickableRowView(frame: NSRect(x: 8, y: y, width: width - 16, height: 46))
            row.wantsLayer = true
            row.layer?.cornerRadius = 8
            row.layer?.backgroundColor = active
                ? ThemePalette.light.accent.withAlphaComponent(0.22).cgColor
                : NSColor.white.withAlphaComponent(0.03).cgColor
            row.onClick = { [weak self] in
                self?.loadVideo(at: idx, autoPlay: true)
            }

            let numLbl = NSTextField(labelWithString: active ? "▶" : "\(idx + 1).")
            numLbl.frame = NSRect(x: 8, y: 14, width: 22, height: 16)
            numLbl.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            numLbl.textColor = active ? ThemePalette.light.accent : NSColor(hex: 0x9CA3AF)
            row.addSubview(numLbl)

            let nameLbl = NSTextField(labelWithString: item.fileName)
            nameLbl.frame = NSRect(x: 32, y: 7, width: row.frame.width - 42, height: 16)
            nameLbl.font = .systemFont(ofSize: 12, weight: active ? .semibold : .regular)
            nameLbl.textColor = active ? .white : NSColor(hex: 0xE5E7EB)
            nameLbl.lineBreakMode = .byTruncatingTail
            row.addSubview(nameLbl)

            let sub = "\(item.formattedDuration) • \(item.formattedSize)"
            let subLbl = NSTextField(labelWithString: sub)
            subLbl.frame = NSRect(x: 32, y: 25, width: row.frame.width - 42, height: 14)
            subLbl.font = .systemFont(ofSize: 10.5)
            subLbl.textColor = NSColor(hex: 0x9CA3AF)
            row.addSubview(subLbl)

            queueCanvas.addSubview(row)
            y += 50
        }

        queueCanvas.frame = NSRect(x: 0, y: 0, width: width, height: max(queueScroll.bounds.height, y + 12))
    }

    private func attachObservers() {
        let interval = CMTime(seconds: 0.15, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            let cur = CMTimeGetSeconds(time)
            if cur.isFinite {
                self.currentTimeLbl.stringValue = AppFormatters.formatDuration(Int64(cur * 1000))
                self.updateSubtitleOverlay(at: cur)
            }
            if let item = self.player.currentItem {
                let dur = CMTimeGetSeconds(item.duration)
                if dur.isFinite && dur > 0 {
                    self.totalTimeLbl.stringValue = AppFormatters.formatDuration(Int64(dur * 1000))
                    self.slider.maxValue = dur
                    self.slider.doubleValue = cur
                }
            }
        }
    }

    private func updatePlayIcon() {
        playBtn.image = NSImage(
            systemSymbolName: isPlaying ? "pause.fill" : "play.fill",
            accessibilityDescription: nil
        )
    }

    private func updateTransportButtons() {
        let hasPrev = currentIndex > 0
        let hasNext = currentIndex + 1 < playlist.count
        prevBtn.isEnabled = hasPrev
        prevBtn.contentTintColor = hasPrev ? .white : NSColor.white.withAlphaComponent(0.28)
        nextBtn.isEnabled = hasNext
        nextBtn.contentTintColor = hasNext ? .white : NSColor.white.withAlphaComponent(0.28)
    }

    private func updateTopToggleButtons() {
        let autoClose = store.settings.closePlayerOnQueueEnd
        autoCloseBtn.layer?.backgroundColor = autoClose
            ? ThemePalette.light.accent.withAlphaComponent(0.22).cgColor
            : NSColor.white.withAlphaComponent(0.08).cgColor
        autoCloseBtn.toolTip = autoClose
            ? "Al terminar la cola, cierra el reproductor y vuelve al panel principal (clic para cambiar)"
            : "Al terminar la cola, mantiene el reproductor abierto (clic para cambiar)"
        autoCloseBtn.attributedTitle = NSAttributedString(
            string: autoClose ? "  Al terminar: Cerrar  " : "  Al terminar: Mantener  ",
            attributes: [
                .foregroundColor: autoClose ? ThemePalette.light.accent : NSColor(hex: 0xD1D5DB),
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
            ]
        )

        autoNextBtn.layer?.backgroundColor = autoAdvanceEnabled
            ? ThemePalette.light.accent.withAlphaComponent(0.22).cgColor
            : NSColor.white.withAlphaComponent(0.08).cgColor
        autoNextBtn.attributedTitle = NSAttributedString(
            string: autoAdvanceEnabled ? "  Auto-siguiente: ON  " : "  Auto-siguiente: OFF  ",
            attributes: [
                .foregroundColor: autoAdvanceEnabled ? ThemePalette.light.accent : NSColor(hex: 0xD1D5DB),
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
            ]
        )

        queueToggleBtn.layer?.backgroundColor = showQueuePanel
            ? ThemePalette.light.accent.withAlphaComponent(0.22).cgColor
            : NSColor.white.withAlphaComponent(0.08).cgColor
        queueToggleBtn.attributedTitle = NSAttributedString(
            string: "  Cola (\(playlist.count))  ",
            attributes: [
                .foregroundColor: showQueuePanel ? ThemePalette.light.accent : NSColor(hex: 0xD1D5DB),
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
            ]
        )
    }

    private func updateFavIcon() {
        let liveFav = store.allVideos.first(where: { $0.id == currentVideo.id })?.isFavorite ?? currentVideo.isFavorite
        favBtn.image = NSImage(systemSymbolName: liveFav ? "heart.fill" : "heart", accessibilityDescription: nil)
        favBtn.contentTintColor = liveFav ? NSColor(hex: 0xFF4D6D) : .white
    }

    @objc private func togglePlayPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            player.rate = currentRate
            isPlaying = true
        }
        updatePlayIcon()
    }

    @objc private func prevTapped() { playPrevious() }
    @objc private func nextTapped() { playNext() }

    private func playPrevious() {
        guard currentIndex > 0 else { return }
        loadVideo(at: currentIndex - 1, autoPlay: true)
    }

    private func playNext() {
        guard currentIndex + 1 < playlist.count else { return }
        loadVideo(at: currentIndex + 1, autoPlay: true)
    }

    @objc private func toggleAutoClose() {
        var next = store.settings
        next.closePlayerOnQueueEnd.toggle()
        store.updateSettings(next)
        updateTopToggleButtons()
    }

    @objc private func toggleAutoNext() {
        autoAdvanceEnabled.toggle()
        updateTopToggleButtons()
    }

    @objc private func toggleQueuePanel() {
        showQueuePanel.toggle()
        queuePane.isHidden = !showQueuePanel
        queueWidthConstraint.constant = showQueuePanel ? 290 : 0
        updateTopToggleButtons()
        if showQueuePanel { rebuildQueueList() }
    }

    @objc private func skipBack10() { seekRelative(-10) }
    @objc private func skipFwd10() { seekRelative(10) }

    private func seekRelative(_ deltaSec: Double) {
        let cur = CMTimeGetSeconds(player.currentTime())
        let target = max(0, (cur.isFinite ? cur : 0) + deltaSec)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        player.seek(to: CMTime(seconds: sender.doubleValue, preferredTimescale: 600))
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        player.volume = Float(sender.doubleValue)
    }

    @objc private func speedChanged(_ sender: NSPopUpButton) {
        let idx = sender.indexOfSelectedItem
        guard idx >= 0 && idx < speeds.count else { return }
        currentRate = speeds[idx]
        if isPlaying {
            player.rate = currentRate
        }
    }

    @objc private func toggleFavorite() {
        if let live = store.allVideos.first(where: { $0.id == currentVideo.id }) {
            store.toggleFavorite(live)
        } else {
            store.toggleFavorite(currentVideo)
        }
        updateFavIcon()
    }

    @objc private func openNative() {
        player.pause()
        isPlaying = false
        updatePlayIcon()
        NSWorkspace.shared.open(URL(fileURLWithPath: currentVideo.filePath))
    }

    @objc private func captureFrame() {
        guard let asset = player.currentItem?.asset else { return }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        let time = player.currentTime()
        do {
            let cgImg = try gen.copyCGImage(at: time, actualTime: nil)
            let rep = NSBitmapImageRep(cgImage: cgImg)
            guard let png = rep.representation(using: .png, properties: [:]) else { return }

            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
            let dir = downloads.appendingPathComponent("VideoSpaces Captures", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let base = (currentVideo.fileName as NSString).deletingPathExtension
            let stamp = Int64(Date().timeIntervalSince1970)
            let outURL = dir.appendingPathComponent("\(base)_frame_\(stamp).png")
            try png.write(to: outURL, options: .atomic)

            captureStatusLbl.stringValue = "✓ Captura guardada en Descargas"
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                self?.captureStatusLbl.stringValue = ""
            }
        } catch {
            captureStatusLbl.stringValue = "No se pudo capturar"
        }
    }
}

private final class FlippedQueueCanvas: NSView {
    override var isFlipped: Bool { true }
}

private final class PlayerLayerHostView: NSView {
    private let playerLayer = AVPlayerLayer()

    var player: AVPlayer? {
        didSet { playerLayer.player = player }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        playerLayer.videoGravity = .resizeAspect
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

private final class PlayerKeyWindow: NSWindow {
    var onSpacePressed: (() -> Void)?
    var onEscapePressed: (() -> Void)?
    var onArrowLeft: (() -> Void)?
    var onArrowRight: (() -> Void)?
    var onNextTrack: (() -> Void)?
    var onPrevTrack: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: onSpacePressed?()
        case 53: onEscapePressed?()
        case 123: onArrowLeft?()
        case 124: onArrowRight?()
        case 45: onNextTrack?() // N
        case 35: onPrevTrack?() // P
        default: super.keyDown(with: event)
        }
    }
}
