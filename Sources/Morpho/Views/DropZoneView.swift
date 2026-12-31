import SwiftUI
import UniformTypeIdentifiers

struct DropZoneView: View {
    let isCompact: Bool
    let language: AppLanguage
    let onPickFiles: () -> Void
    let onPaste: () -> Void
    let onDropURLs: ([URL]) -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: isCompact ? 8 : 14) {
            if isCompact {
                HStack(spacing: 10) {
                    Image(systemName: isTargeted ? "tray.and.arrow.down.fill" : "plus.viewfinder")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(isTargeted ? .accentColor : .secondary)

                    Text(
                        isTargeted
                        ? language.t("Bırakın, listeye eklensin", "Drop to add to queue")
                        : language.t("Yeni dosya veya klasör sürükleyin", "Drop new files or folders")
                    )
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(isTargeted ? .primary : .secondary)

                    Spacer()

                    Button(language.t("Seç...", "Choose...")) {
                        onPickFiles()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            } else {
                Spacer(minLength: 0)

                Image(systemName: isTargeted ? "arrow.down.doc.fill" : "arrow.down.doc")
                    .font(.system(size: 26, weight: .light))
                    .foregroundColor(isTargeted ? .accentColor : .secondary)
                    .scaleEffect(isTargeted ? 1.08 : 1.0)

                VStack(spacing: 4) {
                    Text(
                        isTargeted
                        ? language.t("Dosyaları Buraya Bırakın", "Drop Files Here")
                        : language.t("Dosya bırakın veya seçin", "Drop or select files")
                    )
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.primary)

                    Text(language.t(
                        "Görsel, PDF, video, ses ve veri · ⌘V ile yapıştır",
                        "Images, PDF, video, audio & data · ⌘V to paste"
                    ))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 8) {
                    Button(action: onPickFiles) {
                        Text(language.t("Dosya Seç", "Choose Files"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    Button(action: onPaste) {
                        Text(language.t("Yapıştır", "Paste"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .keyboardShortcut("v", modifiers: [.command])
                }
                .padding(.top, 2)

                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: isCompact ? nil : .infinity)
        .padding(isCompact ? 2 : 16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.primary.opacity(0.12),
                    style: StrokeStyle(lineWidth: isTargeted ? 1.5 : 1, dash: [5, 4])
                )
        )
        .animation(.spring(response: 0.25, dampingFraction: 0.78), value: isTargeted)
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        var handled = false

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let resolvedURL: URL?
                    if let data = item as? Data {
                        resolvedURL = URL(dataRepresentation: data, relativeTo: nil)?.standardizedFileURL
                    } else if let url = item as? URL {
                        resolvedURL = url.standardizedFileURL
                    } else if let nsurl = item as? NSURL {
                        resolvedURL = (nsurl as URL).standardizedFileURL
                    } else {
                        resolvedURL = nil
                    }

                    if let valid = resolvedURL {
                        Task { @MainActor in
                            onDropURLs([valid])
                        }
                    }
                }
            }
        }
        return handled
    }
}
