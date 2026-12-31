import SwiftUI
import AppKit

struct JobRowView: View {
    @ObservedObject var job: ConversionJob
    let ffmpegAvailable: Bool
    let language: AppLanguage
    let onConvertSingle: () -> Void
    let onReveal: (URL) -> Void
    let onRemove: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // File Thumbnail
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                        .frame(width: 36, height: 36)

                    if let thumb = job.thumbnail {
                        Image(nsImage: thumb)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Image(systemName: job.sourceFormat.category.symbolName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }

                // File Name & Size Metadata
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.fileName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    HStack(spacing: 5) {
                        Text(job.sourceFormat.rawValue)
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.07))
                            .foregroundColor(.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                        Text(job.formattedSourceSize)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)

                        if let outSize = job.formattedOutputSize {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundColor(.secondary)

                            Text(outSize)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(.primary)
                        }

                        if let delta = job.sizeDeltaBadge(language: language) {
                            Text(delta.text)
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(delta.isReduction ? Color.green.opacity(0.16) : Color.orange.opacity(0.16))
                                .foregroundColor(delta.isReduction ? .green : .orange)
                                .clipShape(Capsule())
                        }
                    }
                }

                Spacer(minLength: 4)

                // Target Format Menu & Status Actions
                trailingControls
            }

            // Progress or Error Banner
            if case let .converting(progress) = job.status {
                ProgressView(value: progress, total: 1.0)
                    .progressViewStyle(.linear)
                    .tint(.accentColor)
            } else if case let .failed(errMsg) = job.status {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.red)
                    Text(errMsg)
                        .font(.system(size: 10.5))
                        .foregroundColor(.red)
                        .lineLimit(2)
                    Spacer()
                    Button(language.t("Tekrar", "Retry")) {
                        onConvertSingle()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5, weight: .semibold))
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.055 : 0.028))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(statusBorderColor, lineWidth: 1)
        )
        .onHover { hovering in
            isHovering = hovering
        }
        .modifier(CompletedFileDragModifier(status: job.status))
    }

    private var statusBorderColor: Color {
        switch job.status {
        case .completed:
            return Color.green.opacity(0.25)
        case .failed:
            return Color.red.opacity(0.3)
        case .converting:
            return Color.accentColor.opacity(0.35)
        case .pending:
            return Color.primary.opacity(0.07)
        }
    }

    @ViewBuilder
    private var trailingControls: some View {
        switch job.status {
        case .pending, .failed:
            HStack(spacing: 6) {
                Menu {
                    let targets = job.sourceFormat.compatibleTargets(ffmpegAvailable: ffmpegAvailable)
                    ForEach(targets) { fmt in
                        Button {
                            job.targetFormat = fmt
                            job.status = .pending
                        } label: {
                            HStack {
                                Text(fmt.rawValue)
                                if fmt == job.targetFormat {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(job.targetFormat.rawValue)
                            .font(.system(size: 11, weight: .bold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundColor(.accentColor)
                    .clipShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary.opacity(0.75))
                }
                .buttonStyle(.plain)
                .help(language.t("Listeden kaldır", "Remove from list"))
            }

        case .converting:
            ProgressView()
                .controlSize(.small)
                .padding(.trailing, 4)

        case let .completed(outputURL, _):
            HStack(spacing: 6) {
                Button {
                    onReveal(outputURL)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(language.t("Finder'da göster", "Reveal in Finder"))

                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(language.t("Listeden kaldır", "Remove from list"))
            }
        }
    }
}

private struct CompletedFileDragModifier: ViewModifier {
    let status: JobStatus

    func body(content: Content) -> some View {
        if case let .completed(outputURL, _) = status {
            content.onDrag {
                NSItemProvider(object: outputURL as NSURL)
            }
        } else {
            content
        }
    }
}
