import SwiftUI
import AppKit

struct PopoverRootView: View {
    @ObservedObject var engine: ConversionEngine

    @State private var showSettings: Bool
    @State private var showQuickOptions = false
    private let useSolidBackdrop: Bool

    init(
        engine: ConversionEngine,
        initialShowSettings: Bool = false,
        useSolidBackdrop: Bool = false
    ) {
        self.engine = engine
        self._showSettings = State(initialValue: initialShowSettings)
        self.useSolidBackdrop = useSolidBackdrop
    }

    private var lang: AppLanguage { engine.language }

    var body: some View {
        ZStack(alignment: .top) {
            if useSolidBackdrop {
                Color(nsColor: .windowBackgroundColor)
                    .ignoresSafeArea()
            } else {
                VisualEffectBackdrop()
                    .ignoresSafeArea()
            }

            if showSettings {
                SettingsView(engine: engine) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        showSettings = false
                    }
                }
            } else {
                mainConverterBody
            }

            // Floating Toast Pill
            if let toast = engine.toastMessage {
                Text(toast)
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThickMaterial)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                    .padding(.top, 46)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(width: 380, height: 460)
    }

    private var mainConverterBody: some View {
        VStack(spacing: 12) {
            headerBar

            if showQuickOptions {
                quickTuningDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            DropZoneView(
                isCompact: !engine.jobs.isEmpty,
                language: lang,
                onPickFiles: { AppDelegate.shared?.presentFilePicker() },
                onPaste: { engine.pasteFromClipboard() },
                onDropURLs: { urls in engine.addURLs(urls) }
            )

            if !engine.jobs.isEmpty {
                batchControlStrip
                jobQueueList
            }

            Divider()
                .opacity(0.5)

            footerActionBar
        }
        .padding(14)
    }

    // MARK: - Top Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: 24, height: 24)

                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
            }

            Text("Morpho")
                .font(.system(size: 13.5, weight: .semibold))

            Spacer()

            // Quick Tuning Toggle
            headerIconButton(
                symbol: "slider.horizontal.3",
                isActive: showQuickOptions,
                tooltip: lang.t("Kalite ve Boyut Ayarları", "Quality & Size Options")
            ) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                    showQuickOptions.toggle()
                }
            }

            // Pin Popover Open Toggle
            headerIconButton(
                symbol: engine.isPopoverPinned ? "pin.fill" : "pin",
                isActive: engine.isPopoverPinned,
                tooltip: engine.isPopoverPinned
                    ? lang.t("Sabitlemeyi Kaldır", "Unpin Window")
                    : lang.t("Pencereyi Sabitle", "Pin Window")
            ) {
                engine.isPopoverPinned.toggle()
            }

            // Settings Button
            headerIconButton(
                symbol: "gearshape",
                isActive: false,
                tooltip: lang.t("Ayarlar", "Settings")
            ) {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    showSettings = true
                }
            }
        }
    }

    private func headerIconButton(
        symbol: String,
        isActive: Bool,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(isActive ? .accentColor : .secondary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? Color.accentColor.opacity(0.14) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }

    // MARK: - Collapsible Quick Tuning Drawer

    private var quickTuningDrawer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(lang.t("Kalite: %\(Int((engine.options.quality * 100).rounded()))", "Quality: \(Int((engine.options.quality * 100).rounded()))%"))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .frame(width: 78, alignment: .leading)

                Slider(value: $engine.options.quality, in: 0.2...1.0, step: 0.05)
                    .controlSize(.small)
            }

            HStack(spacing: 8) {
                Text(lang.t("Boyut:", "Size:"))
                    .font(.system(size: 11, weight: .medium))
                Picker(lang.t("Boyut", "Size"), selection: $engine.options.resizePreset) {
                    ForEach(ResizePreset.allCases) { preset in
                        Text(preset.localizedTitle(lang)).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Spacer()

                Text(lang.t("Arka Plan:", "Background:"))
                    .font(.system(size: 11, weight: .medium))
                Picker(lang.t("Arka Plan", "Background"), selection: $engine.options.backgroundFill) {
                    ForEach(BackgroundFill.allCases) { bg in
                        Text(bg.localizedTitle(lang)).tag(bg)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 74)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }

    // MARK: - Batch Controls & Job Queue

    private var batchControlStrip: some View {
        VStack(spacing: 6) {
            HStack {
                Text(lang.t("\(engine.jobs.count) dosya", "\(engine.jobs.count) \(engine.jobs.count == 1 ? "file" : "files")"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.secondary)

                if engine.jobs.count >= 2 && !engine.commonAvailableTargets.isEmpty {
                    Menu {
                        ForEach(engine.commonAvailableTargets) { fmt in
                            Button(lang.t("Tümünü \(fmt.rawValue) Yap", "Convert All to \(fmt.rawValue)")) {
                                engine.applyTargetFormatToAll(fmt)
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(lang.t("Tümünü Çevir", "Convert All"))
                                .font(.system(size: 10.5, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Spacer()

                if engine.jobs.contains(where: { $0.status.isCompleted }) {
                    Button(lang.t("Bitenleri Sil", "Clear Done")) {
                        engine.clearCompleted()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                }

                Button(lang.t("Temizle", "Clear")) {
                    engine.clearAll()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .disabled(engine.isBatchRunning)
            }

            if engine.canMergeImagesIntoSinglePDF {
                HStack {
                    Toggle(
                        lang.t("Görselleri tek bir PDF dosyasında birleştir", "Merge images into a single PDF"),
                        isOn: $engine.options.mergeImagesToSinglePDF
                    )
                    .font(.system(size: 11, weight: .medium))
                    .toggleStyle(.checkbox)
                    Spacer()
                }
            }
        }
    }

    private var jobQueueList: some View {
        ScrollView {
            LazyVStack(spacing: 7) {
                ForEach(engine.jobs) { job in
                    JobRowView(
                        job: job,
                        ffmpegAvailable: engine.ffmpegAvailable,
                        language: lang,
                        onConvertSingle: {
                            Task { await engine.convertSingle(job: job) }
                        },
                        onReveal: { url in engine.revealInFinder(url) },
                        onRemove: { engine.removeJob(job) }
                    )
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Bottom Sticky Action Bar

    private var footerActionBar: some View {
        let pendingCount = engine.jobs.filter { !$0.status.isCompleted && !$0.status.isConverting }.count

        return HStack(spacing: 10) {
            HStack(spacing: 4) {
                Image(systemName: "folder")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                Text(engine.destinationMode.localizedTitle(lang))
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                Task {
                    await engine.convertAllPending()
                }
            } label: {
                HStack(spacing: 6) {
                    if engine.isBatchRunning {
                        ProgressView()
                            .controlSize(.small)
                        Text(lang.t("Dönüştürülüyor...", "Converting..."))
                    } else if pendingCount > 0 {
                        Text(lang.t("Dönüştür (\(pendingCount))", "Convert (\(pendingCount))"))
                    } else if !engine.jobs.isEmpty {
                        Image(systemName: "checkmark")
                        Text(lang.t("Tamamlandı", "Done"))
                    } else {
                        Text(lang.t("Dönüştür", "Convert"))
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(pendingCount == 0 || engine.isBatchRunning)
            .keyboardShortcut(.return, modifiers: [.command])
        }
    }
}

// MARK: - Native macOS Vibrancy Material Backdrop

struct VisualEffectBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
