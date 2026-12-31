import Foundation
import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class ConversionEngine: ObservableObject {
    static let shared = ConversionEngine()

    @Published var jobs: [ConversionJob] = []
    @Published var options = ConversionOptions()
    @Published var destinationMode: OutputDestinationMode = .sameFolder
    @Published var customOutputDirectory: URL?
    @Published var isBatchRunning = false
    @Published var toastMessage: String?
    @Published var ffmpegAvailable: Bool = ExternalTools.isFFmpegInstalled
    @Published var language: AppLanguage = .systemDefault
    @Published var isPopoverPinned: Bool = false {
        didSet {
            onPinChanged?(isPopoverPinned)
        }
    }

    var onPinChanged: ((Bool) -> Void)?

    private init() {
        loadPersistedPreferences()
    }

    private init(forPreview: Bool) {
        self.language = .en
    }

    static func makeScreenshotEngine(language: AppLanguage, withSampleJobs: Bool) -> ConversionEngine {
        let engine = ConversionEngine(forPreview: true)
        engine.language = language
        engine.destinationMode = .sameFolder
        if withSampleJobs {
            engine.jobs = [
                ConversionJob(
                    sampleFileName: "hero-banner.png",
                    sourceFormat: .png,
                    targetFormat: .webp,
                    sourceBytes: 2_450_000,
                    status: .completed(outputURL: URL(fileURLWithPath: "/tmp/hero-banner.webp"), outputBytes: 686_000)
                ),
                ConversionJob(
                    sampleFileName: "screen-recording.mov",
                    sourceFormat: .mov,
                    targetFormat: .mp4,
                    sourceBytes: 18_400_000,
                    status: .pending
                ),
                ConversionJob(
                    sampleFileName: "product-specs.md",
                    sourceFormat: .md,
                    targetFormat: .pdf,
                    sourceBytes: 42_000,
                    status: .pending
                )
            ]
        }
        return engine
    }

    func refreshExternalTools() {
        ffmpegAvailable = ExternalTools.isFFmpegInstalled
    }

    // MARK: - Adding Files, Folders & Clipboard

    func addURLs(_ urls: [URL]) {
        refreshExternalTools()
        var discoveredFiles: [URL] = []
        let fm = FileManager.default

        for url in urls {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    if let enumerator = fm.enumerator(
                        at: url,
                        includingPropertiesForKeys: [.isRegularFileKey],
                        options: [.skipsHiddenFiles, .skipsPackageDescendants]
                    ) {
                        for case let fileURL as URL in enumerator {
                            if FileFormat.from(url: fileURL) != nil {
                                discoveredFiles.append(fileURL)
                            }
                        }
                    }
                } else {
                    discoveredFiles.append(url)
                }
            }
        }

        var addedCount = 0
        var unsupportedCount = 0

        for fileURL in discoveredFiles {
            guard let format = FileFormat.from(url: fileURL) else {
                unsupportedCount += 1
                continue
            }
            if jobs.contains(where: { $0.sourceURL == fileURL && !$0.status.isCompleted }) {
                continue
            }
            let job = ConversionJob(sourceURL: fileURL, sourceFormat: format, ffmpegAvailable: ffmpegAvailable)
            jobs.append(job)
            addedCount += 1
        }

        if addedCount == 0 && unsupportedCount > 0 {
            showToast(language.t("Desteklenmeyen dosya biçimi atlandı.", "Unsupported file format skipped."))
        }
    }

    func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            addURLs(urls)
            return
        }

        // Support pasting raw screenshot / copied image directly from macOS clipboard!
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let name = "\(language.t("Pano", "Clipboard"))_\(formatter.string(from: Date())).png"
            let baseDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let target = uniqueOutputURL(in: baseDir, baseName: (name as NSString).deletingPathExtension, ext: "png")
            do {
                try pngData.write(to: target)
                addURLs([target])
                showToast(language.t("Panodaki görsel eklendi", "Image added from clipboard"))
            } catch {
                showToast(language.t("Pano görseli kaydedilemedi", "Could not save clipboard image"))
            }
            return
        }

        showToast(language.t("Panoda dosya veya görsel bulunamadı", "No file or image found in clipboard"))
    }

    // MARK: - Batch Target Helpers

    var commonAvailableTargets: [FileFormat] {
        guard let first = jobs.first else { return [] }
        var intersection = Set(first.sourceFormat.compatibleTargets(ffmpegAvailable: ffmpegAvailable))
        for job in jobs.dropFirst() {
            let targets = Set(job.sourceFormat.compatibleTargets(ffmpegAvailable: ffmpegAvailable))
            intersection.formIntersection(targets)
        }
        return first.sourceFormat.compatibleTargets(ffmpegAvailable: ffmpegAvailable).filter { intersection.contains($0) }
    }

    func applyTargetFormatToAll(_ format: FileFormat) {
        for job in jobs {
            let valid = job.sourceFormat.compatibleTargets(ffmpegAvailable: ffmpegAvailable)
            if valid.contains(format) {
                job.targetFormat = format
                if job.status.isCompleted {
                    job.status = .pending
                }
            }
        }
    }

    var canMergeImagesIntoSinglePDF: Bool {
        let imagePDFJobs = jobs.filter { $0.sourceFormat.category == .image && $0.targetFormat == .pdf }
        return imagePDFJobs.count >= 2
    }

    func removeJob(_ job: ConversionJob) {
        jobs.removeAll { $0.id == job.id }
    }

    func clearCompleted() {
        jobs.removeAll { $0.status.isCompleted }
    }

    func clearAll() {
        guard !isBatchRunning else { return }
        jobs.removeAll()
    }

    // MARK: - Execution

    func convertAllPending() async {
        guard !isBatchRunning else { return }
        let pendingJobs = jobs.filter { !$0.status.isCompleted && !$0.status.isConverting }
        guard !pendingJobs.isEmpty else { return }

        isBatchRunning = true
        defer {
            isBatchRunning = false
            savePersistedPreferences()
        }

        // Special path: Merge multiple images into a single PDF if toggled
        var remainingJobs = pendingJobs
        if options.mergeImagesToSinglePDF {
            let mergeCandidates = remainingJobs.filter { $0.sourceFormat.category == .image && $0.targetFormat == .pdf }
            if mergeCandidates.count >= 2, let firstJob = mergeCandidates.first {
                for job in mergeCandidates { job.status = .converting(0.3) }
                let outDir = resolveOutputDirectory(for: firstJob.sourceURL)
                let mergedName = "\(firstJob.sourceURL.deletingPathExtension().lastPathComponent)_Birlesik"
                let outURL = uniqueOutputURL(in: outDir, baseName: mergedName, ext: "pdf")
                do {
                    try await DocumentConverter.imagesToPDF(
                        imageURLs: mergeCandidates.map(\.sourceURL),
                        sourceFormats: mergeCandidates.map(\.sourceFormat),
                        outputURL: outURL,
                        options: options
                    )
                    let bytes = fileSize(at: outURL)
                    for job in mergeCandidates {
                        job.status = .completed(outputURL: outURL, outputBytes: bytes)
                    }
                } catch {
                    for job in mergeCandidates {
                        job.status = .failed(error.localizedDescription)
                    }
                }
                let mergedIDs = Set(mergeCandidates.map(\.id))
                remainingJobs.removeAll { mergedIDs.contains($0.id) }
            }
        }

        // Process up to 3 jobs concurrently for crisp responsiveness
        let maxConcurrency = 3
        var iterator = remainingJobs.makeIterator()

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<min(maxConcurrency, remainingJobs.count) {
                if let next = iterator.next() {
                    group.addTask { [weak self] in
                        await self?.convertSingle(job: next)
                    }
                }
            }

            while await group.next() != nil {
                if let next = iterator.next() {
                    group.addTask { [weak self] in
                        await self?.convertSingle(job: next)
                    }
                }
            }
        }

        NSSound(named: NSSound.Name("Glass"))?.play()
    }

    func convertSingle(job: ConversionJob) async {
        job.status = .converting(0.05)
        let sourceURL = job.sourceURL
        let sourceFmt = job.sourceFormat
        let targetFmt = job.targetFormat
        let snapOptions = options
        let outDir = resolveOutputDirectory(for: sourceURL)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let proposedOutURL = uniqueOutputURL(in: outDir, baseName: baseName, ext: targetFmt.fileExtension)

        do {
            let finalURL = try await performConversion(
                jobID: job.id,
                sourceURL: sourceURL,
                sourceFormat: sourceFmt,
                targetFormat: targetFmt,
                proposedOutputURL: proposedOutURL,
                options: snapOptions
            )
            let bytes = fileSize(at: finalURL)
            job.status = .completed(outputURL: finalURL, outputBytes: bytes)
        } catch {
            job.status = .failed(error.localizedDescription)
        }
    }

    private func performConversion(
        jobID: UUID,
        sourceURL: URL,
        sourceFormat: FileFormat,
        targetFormat: FileFormat,
        proposedOutputURL: URL,
        options: ConversionOptions
    ) async throws -> URL {
        let updateProgress: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor [weak self] in
                guard let self = self,
                      let job = self.jobs.first(where: { $0.id == jobID }),
                      case .converting = job.status else { return }
                job.status = .converting(min(0.99, max(0.05, value)))
            }
        }

        // 1. Image -> PDF
        if sourceFormat.category == .image && targetFormat == .pdf {
            try await DocumentConverter.imagesToPDF(
                imageURLs: [sourceURL],
                sourceFormats: [sourceFormat],
                outputURL: proposedOutputURL,
                options: options
            )
            return proposedOutputURL
        }

        // 2. Image -> Image
        if sourceFormat.category == .image && targetFormat.category == .image {
            updateProgress(0.35)
            try await ImageConverter.convert(
                inputURL: sourceURL,
                sourceFormat: sourceFormat,
                targetFormat: targetFormat,
                outputURL: proposedOutputURL,
                options: options
            )
            return proposedOutputURL
        }

        // 3. PDF -> Images
        if sourceFormat == .pdf && targetFormat.category == .image {
            return try await DocumentConverter.pdfToImages(
                pdfURL: sourceURL,
                targetFormat: targetFormat,
                proposedOutputURL: proposedOutputURL,
                options: options,
                onProgress: updateProgress
            )
        }

        // 4. Document -> Document / PDF
        if sourceFormat.category == .document && targetFormat.category == .document {
            updateProgress(0.4)
            try await DocumentConverter.convertDocument(
                inputURL: sourceURL,
                sourceFormat: sourceFormat,
                targetFormat: targetFormat,
                outputURL: proposedOutputURL
            )
            return proposedOutputURL
        }

        // 5. Video / Audio -> Video / Audio / Animated GIF
        if sourceFormat.category == .video || sourceFormat.category == .audio {
            try await MediaConverter.convert(
                inputURL: sourceURL,
                sourceFormat: sourceFormat,
                targetFormat: targetFormat,
                outputURL: proposedOutputURL,
                options: options,
                onProgress: updateProgress
            )
            return proposedOutputURL
        }

        // 6. Structured Data -> Data / Markdown Table / HTML Table
        if sourceFormat.category == .data {
            updateProgress(0.5)
            try DataConverter.convert(
                inputURL: sourceURL,
                sourceFormat: sourceFormat,
                targetFormat: targetFormat,
                outputURL: proposedOutputURL
            )
            return proposedOutputURL
        }

        throw ConversionError.unsupportedConversion(from: sourceFormat, to: targetFormat)
    }

    // MARK: - Output Paths & Finder Helpers

    private func resolveOutputDirectory(for sourceURL: URL) -> URL {
        let fm = FileManager.default
        switch destinationMode {
        case .sameFolder:
            let dir = sourceURL.deletingLastPathComponent()
            if fm.isWritableFile(atPath: dir.path) { return dir }
            return fm.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? dir
        case .downloads:
            return fm.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? sourceURL.deletingLastPathComponent()
        case .desktop:
            return fm.urls(for: .desktopDirectory, in: .userDomainMask).first ?? sourceURL.deletingLastPathComponent()
        case .custom:
            if let custom = customOutputDirectory, fm.isWritableFile(atPath: custom.path) {
                return custom
            }
            return sourceURL.deletingLastPathComponent()
        }
    }

    private func uniqueOutputURL(in directory: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent("\(baseName).\(ext)")
        var counter = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName)_\(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    private func fileSize(at url: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }
        var total: Int64 = 0
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let fileURL as URL in enumerator {
                let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
                total += Int64(vals?.fileSize ?? 0)
            }
        }
        return total
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openOutput(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func showToast(_ text: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            toastMessage = text
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if toastMessage == text {
                withAnimation(.easeOut(duration: 0.2)) {
                    toastMessage = nil
                }
            }
        }
    }

    // MARK: - Preferences & Launch at Login

    var launchAtLoginEnabled: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                objectWillChange.send()
            } catch {
                showToast(language.t("Otomatik başlatma ayarı güncellenemedi", "Could not update launch at login"))
            }
        }
    }

    private func loadPersistedPreferences() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "morpho.quality") != nil {
            options.quality = max(0.1, min(1.0, defaults.double(forKey: "morpho.quality")))
        }
        if defaults.object(forKey: "morpho.stripMetadata") != nil {
            options.stripMetadata = defaults.bool(forKey: "morpho.stripMetadata")
        }
        if let modeRaw = defaults.string(forKey: "morpho.destMode"),
           let mode = OutputDestinationMode(rawValue: modeRaw) {
            destinationMode = mode
        }
        if let customPath = defaults.string(forKey: "morpho.customDir") {
            customOutputDirectory = URL(fileURLWithPath: customPath)
        }
        if let langRaw = defaults.string(forKey: "morpho.language"),
           let lang = AppLanguage(rawValue: langRaw) {
            language = lang
        }
    }

    func savePersistedPreferences() {
        let defaults = UserDefaults.standard
        defaults.set(options.quality, forKey: "morpho.quality")
        defaults.set(options.stripMetadata, forKey: "morpho.stripMetadata")
        defaults.set(destinationMode.rawValue, forKey: "morpho.destMode")
        defaults.set(customOutputDirectory?.path, forKey: "morpho.customDir")
        defaults.set(language.rawValue, forKey: "morpho.language")
    }
}
