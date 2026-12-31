import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var engine: ConversionEngine
    let onClose: () -> Void

    @State private var copiedBrewCommand = false

    private var lang: AppLanguage { engine.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                Button(action: onClose) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .bold))
                        Text(lang.t("Geri", "Back"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)

                Spacer()

                Text(lang.t("Ayarlar", "Settings"))
                    .font(.system(size: 13.5, weight: .semibold))

                Spacer()

                // Balance spacing
                Color.clear.frame(width: 44, height: 1)
            }
            .padding(.bottom, 2)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Language Card
                    settingsCard(title: lang.t("Dil / Language", "Language / Dil"), icon: "globe") {
                        Picker(lang.t("Dil", "Language"), selection: $engine.language) {
                            ForEach(AppLanguage.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .onChange(of: engine.language) { _ in
                            engine.savePersistedPreferences()
                        }
                    }

                    // Output Folder Card
                    settingsCard(title: lang.t("Çıktı Konumu", "Output Location"), icon: "folder.badge.gearshape") {
                        Picker(lang.t("Kaydetme Yeri", "Save to"), selection: $engine.destinationMode) {
                            ForEach(OutputDestinationMode.allCases) { mode in
                                Text(mode.localizedTitle(lang)).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .onChange(of: engine.destinationMode) { newValue in
                            if newValue == .custom && engine.customOutputDirectory == nil {
                                AppDelegate.shared?.presentCustomOutputFolderPicker()
                            } else {
                                engine.savePersistedPreferences()
                            }
                        }

                        if engine.destinationMode == .custom {
                            HStack {
                                Text(engine.customOutputDirectory?.path ?? lang.t("Klasör seçilmedi", "No folder selected"))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button(lang.t("Seç...", "Choose...")) {
                                    AppDelegate.shared?.presentCustomOutputFolderPicker()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    // Privacy & Defaults Card
                    settingsCard(title: lang.t("Gizlilik ve Görsel Varsayılanları", "Privacy & Image Defaults"), icon: "lock.shield") {
                        Toggle(isOn: $engine.options.stripMetadata) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(lang.t("EXIF ve GPS Konum Verilerini Temizle", "Strip EXIF & GPS Metadata"))
                                    .font(.system(size: 12, weight: .medium))
                                Text(lang.t(
                                    "Dönüştürülen fotoğraflardan kamera ve konum bilgilerini siler",
                                    "Removes camera and location details from converted photos"
                                ))
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .onChange(of: engine.options.stripMetadata) { _ in
                            engine.savePersistedPreferences()
                        }

                        HStack {
                            Text(lang.t("Varsayılan Kalite", "Default Quality"))
                                .font(.system(size: 12))
                            Spacer()
                            Text(lang.t("%\(Int((engine.options.quality * 100).rounded()))", "\(Int((engine.options.quality * 100).rounded()))%"))
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundColor(.accentColor)
                        }
                        Slider(value: $engine.options.quality, in: 0.2...1.0, step: 0.05)
                            .onChange(of: engine.options.quality) { _ in
                                engine.savePersistedPreferences()
                            }
                    }

                    // System & Codec Status Card
                    settingsCard(title: lang.t("Sistem ve Kodek Desteği", "System & Codec Support"), icon: "cpu") {
                        Toggle(
                            lang.t("Mac Açıldığında Otomatik Başlat", "Launch at Login"),
                            isOn: Binding(
                                get: { engine.launchAtLoginEnabled },
                                set: { engine.launchAtLoginEnabled = $0 }
                            )
                        )
                        .font(.system(size: 12, weight: .medium))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        Divider()

                        HStack(spacing: 8) {
                            Circle()
                                .fill(engine.ffmpegAvailable ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(
                                    engine.ffmpegAvailable
                                    ? lang.t("FFmpeg Algılandı (Tüm Video/MP3 Kodekleri Aktif)", "FFmpeg Detected (All Video/MP3 Codecs Active)")
                                    : lang.t("Yerel macOS Motoru Aktif", "Native macOS Engine Active")
                                )
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(
                                    engine.ffmpegAvailable
                                    ? lang.t("MP3, WebM, MKV dahil tüm gelişmiş kodekler hazır.", "All advanced codecs including MP3, WebM, and MKV are ready.")
                                    : lang.t(
                                        "PNG, JPG, HEIC, WebP, SVG, ICO, PDF, MOV→MP4/GIF, WAV, M4A, FLAC, JSON/CSV/YAML ek kurulumsuz çalışır. MP3/WebM/MKV için FFmpeg kurabilirsiniz.",
                                        "PNG, JPG, HEIC, WebP, SVG, ICO, PDF, MOV→MP4/GIF, WAV, M4A, FLAC, JSON/CSV/YAML work out of the box. Install FFmpeg for MP3/WebM/MKV."
                                    )
                                )
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                            }
                        }

                        if !engine.ffmpegAvailable {
                            HStack {
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString("brew install ffmpeg webp libavif", forType: .string)
                                    copiedBrewCommand = true
                                } label: {
                                    Label(
                                        copiedBrewCommand
                                            ? lang.t("Komut Kopyalandı!", "Command Copied!")
                                            : lang.t("Homebrew Komutunu Kopyala", "Copy Homebrew Command"),
                                        systemImage: copiedBrewCommand ? "checkmark" : "terminal"
                                    )
                                    .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button(lang.t("Yeniden Tara", "Rescan")) {
                                    engine.refreshExternalTools()
                                }
                                .buttonStyle(.borderless)
                                .font(.system(size: 11))
                            }
                        }
                    }

                    // Quit Button
                    HStack {
                        Text(lang.t("Morpho v1.0 · %100 Çevrimdışı & Güvenli", "Morpho v1.0 · 100% Offline & Private"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button(role: .destructive) {
                            NSApp.terminate(nil)
                        } label: {
                            Label(lang.t("Uygulamadan Çık", "Quit Morpho"), systemImage: "power")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(14)
    }

    private func settingsCard<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.accentColor)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}
