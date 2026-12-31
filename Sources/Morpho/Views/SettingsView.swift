import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var engine: ConversionEngine
    let onClose: () -> Void

    @State private var copiedBrewCommand = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                Button(action: onClose) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .bold))
                        Text("Geri")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)

                Spacer()

                Text("Ayarlar")
                    .font(.system(size: 13.5, weight: .semibold))

                Spacer()

                // Balance spacing
                Color.clear.frame(width: 44, height: 1)
            }
            .padding(.bottom, 2)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Output Folder Card
                    settingsCard(title: "Çıktı Konumu", icon: "folder.badge.gearshape") {
                        Picker("Kaydetme Yeri", selection: $engine.destinationMode) {
                            ForEach(OutputDestinationMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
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
                                Text(engine.customOutputDirectory?.path ?? "Klasör seçilmedi")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button("Seç...") {
                                    AppDelegate.shared?.presentCustomOutputFolderPicker()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    // Privacy & Defaults Card
                    settingsCard(title: "Gizlilik ve Görsel Varsayılanları", icon: "lock.shield") {
                        Toggle(isOn: $engine.options.stripMetadata) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("EXIF ve GPS Konum Verilerini Temizle")
                                    .font(.system(size: 12, weight: .medium))
                                Text("Dönüştürülen fotoğraflardan kamera ve konum bilgilerini siler")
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
                            Text("Varsayılan Kalite")
                                .font(.system(size: 12))
                            Spacer()
                            Text("%\(Int((engine.options.quality * 100).rounded()))")
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundColor(.accentColor)
                        }
                        Slider(value: $engine.options.quality, in: 0.2...1.0, step: 0.05)
                            .onChange(of: engine.options.quality) { _ in
                                engine.savePersistedPreferences()
                            }
                    }

                    // System & Codec Status Card
                    settingsCard(title: "Sistem ve Kodek Desteği", icon: "cpu") {
                        Toggle(
                            "Mac Açıldığında Otomatik Başlat",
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
                                Text(engine.ffmpegAvailable ? "FFmpeg Algılandı (Tüm Video/MP3 Kodekleri Aktif)" : "Yerel macOS Motoru Aktif")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(
                                    engine.ffmpegAvailable
                                    ? "MP3, WebM, MKV dahil tüm gelişmiş kodekler hazır."
                                    : "PNG, JPG, HEIC, WebP, SVG, ICO, PDF, MOV→MP4/GIF, WAV, M4A, FLAC, JSON/CSV/YAML ek kurulumsuz çalışır. MP3/WebM/MKV için FFmpeg kurabilirsiniz."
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
                                        copiedBrewCommand ? "Komut Kopyalandı!" : "Homebrew Komutunu Kopyala",
                                        systemImage: copiedBrewCommand ? "checkmark" : "terminal"
                                    )
                                    .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Yeniden Tara") {
                                    engine.refreshExternalTools()
                                }
                                .buttonStyle(.borderless)
                                .font(.system(size: 11))
                            }
                        }
                    }

                    // Quit Button
                    HStack {
                        Text("Morpho v1.0 · %100 Çevrimdışı & Güvenli")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button(role: .destructive) {
                            NSApp.terminate(nil)
                        } label: {
                            Label("Uygulamadan Çık", systemImage: "power")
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
