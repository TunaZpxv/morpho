import Foundation
import AppKit
import SwiftUI
import ImageIO

enum ResizePreset: String, CaseIterable, Identifiable {
    case original = "Orijinal"
    case half = "%50 Boyut"
    case max1920 = "Maks 1920px"
    case max1080 = "Maks 1080px"

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .original: return lang.t("Orijinal", "Original")
        case .half: return lang.t("%50 Boyut", "50% Size")
        case .max1920: return lang.t("Maks 1920px", "Max 1920px")
        case .max1080: return lang.t("Maks 1080px", "Max 1080px")
        }
    }

    func targetMaxDimension(width: Int, height: Int) -> Int {
        let currentMax = max(width, height)
        switch self {
        case .original:
            return currentMax
        case .half:
            return max(16, currentMax / 2)
        case .max1920:
            return min(currentMax, 1920)
        case .max1080:
            return min(currentMax, 1080)
        }
    }
}

enum BackgroundFill: String, CaseIterable, Identifiable {
    case white = "Beyaz"
    case black = "Siyah"

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .white: return lang.t("Beyaz", "White")
        case .black: return lang.t("Siyah", "Black")
        }
    }

    var cgColor: CGColor {
        switch self {
        case .white:
            return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black:
            return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }
}

enum OutputDestinationMode: String, CaseIterable, Identifiable {
    case sameFolder = "Kaynakla Aynı Klasör"
    case downloads = "İndirilenler"
    case desktop = "Masaüstü"
    case custom = "Özel Klasör..."

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .sameFolder: return lang.t("Kaynakla Aynı Klasör", "Same Folder as Source")
        case .downloads: return lang.t("İndirilenler", "Downloads")
        case .desktop: return lang.t("Masaüstü", "Desktop")
        case .custom: return lang.t("Özel Klasör...", "Custom Folder...")
        }
    }
}

struct ConversionOptions: Equatable {
    var quality: Double = 0.85
    var resizePreset: ResizePreset = .original
    var backgroundFill: BackgroundFill = .white
    var stripMetadata: Bool = true
    var mergeImagesToSinglePDF: Bool = false
    var gifFPS: Int = 10
}

enum JobStatus: Equatable {
    case pending
    case converting(Double)
    case completed(outputURL: URL, outputBytes: Int64)
    case failed(String)

    var isConverting: Bool {
        if case .converting = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }
}

@MainActor
final class ConversionJob: Identifiable, ObservableObject {
    let id = UUID()
    let sourceURL: URL
    let sourceFormat: FileFormat
    let sourceBytes: Int64

    @Published var targetFormat: FileFormat
    @Published var status: JobStatus = .pending
    @Published var thumbnail: NSImage?

    init(sourceURL: URL, sourceFormat: FileFormat, ffmpegAvailable: Bool) {
        self.sourceURL = sourceURL
        self.sourceFormat = sourceFormat
        self.targetFormat = sourceFormat.defaultTarget(ffmpegAvailable: ffmpegAvailable)

        let attrs = try? FileManager.default.attributesOfItem(atPath: sourceURL.path)
        self.sourceBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        loadThumbnailAsync()
    }

    init(
        sampleFileName: String,
        sourceFormat: FileFormat,
        targetFormat: FileFormat,
        sourceBytes: Int64,
        status: JobStatus
    ) {
        self.sourceURL = URL(fileURLWithPath: "/tmp/\(sampleFileName)")
        self.sourceFormat = sourceFormat
        self.targetFormat = targetFormat
        self.sourceBytes = sourceBytes
        self.status = status
    }

    var fileName: String {
        sourceURL.lastPathComponent
    }

    var formattedSourceSize: String {
        ByteCountFormatter.string(fromByteCount: sourceBytes, countStyle: .file)
    }

    func sizeDeltaBadge(language: AppLanguage) -> (text: String, isReduction: Bool)? {
        guard case let .completed(_, outputBytes) = status,
              sourceBytes > 0,
              outputBytes > 0 else {
            return nil
        }
        let ratio = (Double(outputBytes) - Double(sourceBytes)) / Double(sourceBytes)
        let percent = Int((ratio * 100.0).rounded())
        if percent < 0 {
            return (language.t("%\(abs(percent)) daha küçük", "\(abs(percent))% smaller"), true)
        } else if percent == 0 {
            return (language.t("Aynı boyut", "Same size"), true)
        } else {
            return ("+%\(percent)", false)
        }
    }

    var formattedOutputSize: String? {
        guard case let .completed(_, outputBytes) = status, outputBytes > 0 else {
            return nil
        }
        return ByteCountFormatter.string(fromByteCount: outputBytes, countStyle: .file)
    }

    private func loadThumbnailAsync() {
        let url = sourceURL
        let category = sourceFormat.category
        Task.detached(priority: .utility) {
            var thumbImage: NSImage?
            if category == .image,
               let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) {
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 96
                ]
                if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                    thumbImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }

            if thumbImage != nil {
                let resolved = thumbImage
                await MainActor.run { [weak self] in
                    self?.thumbnail = resolved
                }
            } else {
                await MainActor.run { [weak self] in
                    self?.thumbnail = NSWorkspace.shared.icon(forFile: url.path)
                }
            }
        }
    }
}
