import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main
struct MorphoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)

        if let idx = CommandLine.arguments.firstIndex(of: "--render-screenshots"),
           CommandLine.arguments.count > idx + 1 {
            let outputDir = URL(fileURLWithPath: CommandLine.arguments[idx + 1])
            renderShowcaseScreenshots(to: outputDir)
            NSApp.terminate(nil)
            return
        }

        setupPopover()
        setupStatusItem()
        setupOutsideClickMonitor()

        ConversionEngine.shared.onPinChanged = { [weak self] pinned in
            self?.popover.behavior = pinned ? .applicationDefined : .transient
        }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        ConversionEngine.shared.addURLs(urls)
        showPopover()
    }

    private func setupPopover() {
        popover.contentSize = NSSize(width: 380, height: 460)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: PopoverRootView(engine: ConversionEngine.shared)
        )
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        let lang = ConversionEngine.shared.language
        if let img = NSImage(
            systemSymbolName: "arrow.triangle.2.circlepath.circle.fill",
            accessibilityDescription: lang.t("Morpho Dosya Dönüştürücü", "Morpho File Converter")
        )?.withSymbolConfiguration(config) {
            img.isTemplate = true
            button.image = img
        } else {
            button.title = "⇄"
        }
        button.toolTip = lang.t(
            "Morpho — Dosyaları buraya sürükleyin veya tıklayın",
            "Morpho — Drop files here or click"
        )

        let dropView = StatusItemDropView(frame: button.bounds)
        dropView.autoresizingMask = [.width, .height]
        dropView.onLeftClick = { [weak self] in
            self?.togglePopover()
        }
        dropView.onRightClick = { [weak self] event in
            self?.showContextMenu(with: event)
        }
        dropView.onFilesDropped = { [weak self] urls in
            Task { @MainActor in
                ConversionEngine.shared.addURLs(urls)
                self?.showPopover()
            }
        }
        button.addSubview(dropView)
    }

    private func setupOutsideClickMonitor() {
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                if self.popover.isShown && !ConversionEngine.shared.isPopoverPinned && self.popover.behavior == .transient {
                    self.closePopover()
                }
            }
        }
    }

    func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() {
        popover.performClose(nil)
    }

    // MARK: - Native File & Folder Pickers (Keeps Popover Open)

    func presentFilePicker() {
        let previousBehavior = popover.behavior
        popover.behavior = .applicationDefined

        let lang = ConversionEngine.shared.language
        let panel = NSOpenPanel()
        panel.title = lang.t("Dönüştürülecek Dosyaları Seçin", "Select Files to Convert")
        panel.prompt = lang.t("Ekle", "Add")
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = FileFormat.allSupportedExtensions.compactMap { UTType(filenameExtension: $0) }

        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            Task { @MainActor in
                if response == .OK && !panel.urls.isEmpty {
                    ConversionEngine.shared.addURLs(panel.urls)
                }
                self?.popover.behavior = ConversionEngine.shared.isPopoverPinned ? .applicationDefined : previousBehavior
                self?.showPopover()
            }
        }
    }

    func presentCustomOutputFolderPicker() {
        let previousBehavior = popover.behavior
        popover.behavior = .applicationDefined

        let lang = ConversionEngine.shared.language
        let panel = NSOpenPanel()
        panel.title = lang.t("Çıktı Klasörünü Seçin", "Select Output Folder")
        panel.prompt = lang.t("Klasörü Seç", "Select Folder")
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true

        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            Task { @MainActor in
                if response == .OK, let folder = panel.url {
                    ConversionEngine.shared.customOutputDirectory = folder
                    ConversionEngine.shared.destinationMode = .custom
                    ConversionEngine.shared.savePersistedPreferences()
                }
                self?.popover.behavior = ConversionEngine.shared.isPopoverPinned ? .applicationDefined : previousBehavior
                self?.showPopover()
            }
        }
    }

    private func showContextMenu(with event: NSEvent) {
        guard let button = statusItem.button else { return }
        let lang = ConversionEngine.shared.language
        let menu = NSMenu()
        menu.addItem(withTitle: lang.t("Morpho'yu Aç", "Open Morpho"), action: #selector(handleOpenAction), keyEquivalent: "")
        menu.addItem(withTitle: lang.t("Panodan Yapıştır", "Paste from Clipboard"), action: #selector(handlePasteAction), keyEquivalent: "v")
        menu.addItem(.separator())
        menu.addItem(withTitle: lang.t("Morpho'dan Çık", "Quit Morpho"), action: #selector(handleQuitAction), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        NSMenu.popUpContextMenu(menu, with: event, for: button)
    }

    private func renderShowcaseScreenshots(to outputDir: URL) {
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let homeEngine = ConversionEngine.makeScreenshotEngine(language: .en, withSampleJobs: false)
        let queueEngine = ConversionEngine.makeScreenshotEngine(language: .en, withSampleJobs: true)
        let settingsEngine = ConversionEngine.makeScreenshotEngine(language: .en, withSampleJobs: false)

        let shots: [(name: String, view: PopoverRootView)] = [
            ("screenshot-home.png", PopoverRootView(engine: homeEngine, initialShowSettings: false, useSolidBackdrop: true)),
            ("screenshot-queue.png", PopoverRootView(engine: queueEngine, initialShowSettings: false, useSolidBackdrop: true)),
            ("screenshot-settings.png", PopoverRootView(engine: settingsEngine, initialShowSettings: true, useSolidBackdrop: true))
        ]

        let size = NSSize(width: 436, height: 516)
        let scale = 2

        for shot in shots {
            let framed = ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.93, green: 0.95, blue: 0.98),
                        Color(red: 0.89, green: 0.91, blue: 0.97)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                shot.view
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 22, y: 10)
                    .padding(28)
            }
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .light)

            let hostingView = NSHostingView(rootView: framed)
            hostingView.frame = NSRect(origin: .zero, size: size)
            hostingView.appearance = NSAppearance(named: .aqua)

            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.appearance = NSAppearance(named: .aqua)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentView = hostingView
            window.orderBack(nil)

            hostingView.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            hostingView.layoutSubtreeIfNeeded()

            if let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(size.width) * scale,
                pixelsHigh: Int(size.height) * scale,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) {
                rep.size = size
                hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
                if let pngData = rep.representation(using: .png, properties: [:]) {
                    let target = outputDir.appendingPathComponent(shot.name)
                    try? pngData.write(to: target)
                }
            }

            window.orderOut(nil)
        }
    }

    @objc private func handleOpenAction() {
        showPopover()
    }

    @objc private func handlePasteAction() {
        showPopover()
        ConversionEngine.shared.pasteFromClipboard()
    }

    @objc private func handleQuitAction() {
        NSApp.terminate(nil)
    }
}

// MARK: - Menu Bar Icon Drag & Drop Overlay View

final class StatusItemDropView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onFilesDropped: (([URL]) -> Void)?

    private var isDragHighlighted = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if isDragHighlighted {
            NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5)
            path.fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(event)
        } else {
            (superview as? NSButton)?.highlight(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                (self?.superview as? NSButton)?.highlight(false)
            }
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let valid = sender.draggingPasteboard.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        isDragHighlighted = valid
        return valid ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragHighlighted = false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragHighlighted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragHighlighted = false
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return false
        }
        onFilesDropped?(urls)
        return true
    }
}
