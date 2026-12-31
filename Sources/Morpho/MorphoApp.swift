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
        if let img = NSImage(
            systemSymbolName: "arrow.triangle.2.circlepath.circle.fill",
            accessibilityDescription: "Morpho Dosya Dönüştürücü"
        )?.withSymbolConfiguration(config) {
            img.isTemplate = true
            button.image = img
        } else {
            button.title = "⇄"
        }
        button.toolTip = "Morpho — Dosyaları buraya sürükleyin veya tıklayın"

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

        let panel = NSOpenPanel()
        panel.title = "Dönüştürülecek Dosyaları Seçin"
        panel.prompt = "Ekle"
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

        let panel = NSOpenPanel()
        panel.title = "Çıktı Klasörünü Seçin"
        panel.prompt = "Klasörü Seç"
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
        let menu = NSMenu()
        menu.addItem(withTitle: "Morpho'yu Aç", action: #selector(handleOpenAction), keyEquivalent: "")
        menu.addItem(withTitle: "Panodan Yapıştır", action: #selector(handlePasteAction), keyEquivalent: "v")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Morpho'dan Çık", action: #selector(handleQuitAction), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        NSMenu.popUpContextMenu(menu, with: event, for: button)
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
