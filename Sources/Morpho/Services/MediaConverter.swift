import Foundation
import AVFoundation
import CoreMedia
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum MediaConverter {
    static func convert(
        inputURL: URL,
        sourceFormat: FileFormat,
        targetFormat: FileFormat,
        outputURL: URL,
        options: ConversionOptions,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        // 1. Animated GIF output from Video (100% Native AVAssetImageGenerator + CGImageDestination, or FFmpeg palettegen)
        if targetFormat == .gif && sourceFormat.category == .video {
            if let ffmpeg = ExternalTools.ffmpegPath, (sourceFormat == .webm || sourceFormat == .mkv) {
                try await convertGIFViaFFmpeg(ffmpeg: ffmpeg, inputURL: inputURL, outputURL: outputURL, options: options)
                onProgress(1.0)
                return
            }
            do {
                try await exportVideoToAnimatedGIFNative(
                    inputURL: inputURL,
                    outputURL: outputURL,
                    options: options,
                    onProgress: onProgress
                )
                return
            } catch {
                if let ffmpeg = ExternalTools.ffmpegPath {
                    try await convertGIFViaFFmpeg(ffmpeg: ffmpeg, inputURL: inputURL, outputURL: outputURL, options: options)
                    onProgress(1.0)
                    return
                }
                throw error
            }
        }

        // 2. Video -> Video (MP4 / MOV / WebM / MKV)
        if targetFormat.category == .video {
            if (targetFormat == .mp4 || targetFormat == .mov) && (sourceFormat == .mp4 || sourceFormat == .mov) {
                do {
                    try await exportViaAVFoundation(
                        inputURL: inputURL,
                        outputURL: outputURL,
                        preset: AVAssetExportPresetHighestQuality,
                        fileType: targetFormat == .mp4 ? .mp4 : .mov,
                        onProgress: onProgress
                    )
                    return
                } catch {
                    if let ffmpeg = ExternalTools.ffmpegPath {
                        try await convertMediaViaFFmpeg(ffmpeg: ffmpeg, inputURL: inputURL, targetFormat: targetFormat, outputURL: outputURL)
                        onProgress(1.0)
                        return
                    }
                    throw error
                }
            }

            guard let ffmpeg = ExternalTools.ffmpegPath else {
                throw ConversionError.missingExternalTool(
                    tool: "FFmpeg",
                    hint: "\(targetFormat.rawValue) video çıktısı için Ayarlar'dan veya 'brew install ffmpeg' komutuyla FFmpeg kurabilirsiniz."
                )
            }
            try await convertMediaViaFFmpeg(ffmpeg: ffmpeg, inputURL: inputURL, targetFormat: targetFormat, outputURL: outputURL)
            onProgress(1.0)
            return
        }

        // 3. Video or Audio -> Audio (M4A, WAV, FLAC, AIFF, MP3)
        if targetFormat.category == .audio {
            if targetFormat == .mp3 {
                guard let ffmpeg = ExternalTools.ffmpegPath else {
                    throw ConversionError.missingExternalTool(
                        tool: "FFmpeg",
                        hint: "MP3 kodlaması için 'brew install ffmpeg' kurabilir veya kayıpsız/yerel M4A ve WAV biçimlerini seçebilirsiniz."
                    )
                }
                try await ProcessRunner.run(
                    executable: ffmpeg,
                    arguments: ["-y", "-i", inputURL.path, "-vn", "-codec:a", "libmp3lame", "-q:a", "2", outputURL.path]
                )
                onProgress(1.0)
                return
            }

            // If FFmpeg is installed and source is MKV/WebM, let FFmpeg handle audio extraction directly
            if let ffmpeg = ExternalTools.ffmpegPath, (sourceFormat == .webm || sourceFormat == .mkv) {
                try await convertMediaViaFFmpeg(ffmpeg: ffmpeg, inputURL: inputURL, targetFormat: targetFormat, outputURL: outputURL)
                onProgress(1.0)
                return
            }

            // Native macOS Audio Pipeline:
            // If source is Video and target is M4A -> direct AVAssetExportSession
            if sourceFormat.category == .video && targetFormat == .m4a {
                try await exportViaAVFoundation(
                    inputURL: inputURL,
                    outputURL: outputURL,
                    preset: AVAssetExportPresetAppleM4A,
                    fileType: .m4a,
                    onProgress: onProgress
                )
                return
            }

            // If source is Video and target is WAV/FLAC/AIFF -> extract M4A first, then afconvert
            if sourceFormat.category == .video {
                let tempM4A = FileManager.default.temporaryDirectory
                    .appendingPathComponent("morpho_audio_\(UUID().uuidString).m4a")
                defer { try? FileManager.default.removeItem(at: tempM4A) }

                try await exportViaAVFoundation(
                    inputURL: inputURL,
                    outputURL: tempM4A,
                    preset: AVAssetExportPresetAppleM4A,
                    fileType: .m4a,
                    onProgress: { p in onProgress(p * 0.6) }
                )
                try await runAfconvert(inputURL: tempM4A, targetFormat: targetFormat, outputURL: outputURL)
                onProgress(1.0)
                return
            }

            // Pure Audio -> Audio via built-in /usr/bin/afconvert
            try await runAfconvert(inputURL: inputURL, targetFormat: targetFormat, outputURL: outputURL)
            onProgress(1.0)
            return
        }

        throw ConversionError.unsupportedConversion(from: sourceFormat, to: targetFormat)
    }

    // MARK: - Native AVAssetExportSession

    private static func exportViaAVFoundation(
        inputURL: URL,
        outputURL: URL,
        preset: String,
        fileType: AVFileType,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try? FileManager.default.removeItem(at: outputURL)
        let asset = AVURLAsset(url: inputURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ConversionError.encodingFailed("AVFoundation aktarım oturumu başlatılamadı.")
        }

        guard session.supportedFileTypes.contains(fileType) else {
            throw ConversionError.encodingFailed("Bu medya dosyası yerel olarak hedef biçime aktarılamıyor.")
        }

        session.outputURL = outputURL
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true

        let progressTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                onProgress(Double(session.progress))
            }
        }
        defer { progressTask.cancel() }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously {
                cont.resume()
            }
        }

        if let err = session.error {
            throw err
        }
        guard session.status == .completed else {
            throw ConversionError.encodingFailed("Medya aktarımı tamamlanamadı (Durum: \(session.status.rawValue)).")
        }
        onProgress(1.0)
    }

    // MARK: - 100% Native Video -> Animated GIF (Zero Dependencies)

    private static func exportVideoToAnimatedGIFNative(
        inputURL: URL,
        outputURL: URL,
        options: ConversionOptions,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: inputURL)
        let durationTime = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(durationTime)
        guard durationSeconds.isFinite, durationSeconds > 0 else {
            throw ConversionError.unreadableSource("Video süresi okunamadı.")
        }

        // Cap native GIF frame count to keep memory & file size practical (up to 300 frames)
        let requestedFPS = max(4, min(20, options.gifFPS))
        let totalFrames = max(2, min(300, Int((durationSeconds * Double(requestedFPS)).rounded())))
        let frameDelay = durationSeconds / Double(totalFrames)

        let maxDim: CGFloat
        switch options.resizePreset {
        case .original: maxDim = 800
        case .half: maxDim = 540
        case .max1920: maxDim = 960
        case .max1080: maxDim = 720
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDim, height: maxDim)
        let tolerance = CMTime(seconds: max(0.02, frameDelay * 0.4), preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            totalFrames,
            nil
        ) else {
            throw ConversionError.encodingFailed("GIF hedef dosyası oluşturulamadı.")
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(destination, fileProps as CFDictionary)

        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frameDelay,
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay
            ]
        ]

        var addedFrames = 0
        for idx in 0..<totalFrames {
            let timestamp = min(durationSeconds - 0.001, Double(idx) * frameDelay)
            let cmTime = CMTime(seconds: max(0, timestamp), preferredTimescale: 600)
            if let cgImage = try? generator.copyCGImage(at: cmTime, actualTime: nil) {
                CGImageDestinationAddImage(destination, cgImage, frameProps as CFDictionary)
                addedFrames += 1
            }
            onProgress(Double(idx + 1) / Double(totalFrames))
        }

        guard addedFrames > 0, CGImageDestinationFinalize(destination) else {
            throw ConversionError.encodingFailed("Animasyonlu GIF kareleri yazılamadı.")
        }
    }

    // MARK: - Built-in macOS /usr/bin/afconvert

    private static func runAfconvert(
        inputURL: URL,
        targetFormat: FileFormat,
        outputURL: URL
    ) async throws {
        var args: [String]
        switch targetFormat {
        case .wav:
            args = ["-f", "WAVE", "-d", "LEI16@44100", inputURL.path, outputURL.path]
        case .m4a:
            args = ["-f", "m4af", "-d", "aac", "-b", "192000", inputURL.path, outputURL.path]
        case .aiff:
            args = ["-f", "AIFF", "-d", "BEI16", inputURL.path, outputURL.path]
        case .flac:
            args = ["-f", "flac", "-d", "flac", inputURL.path, outputURL.path]
        default:
            throw ConversionError.unsupportedConversion(from: .wav, to: targetFormat)
        }

        do {
            try await ProcessRunner.run(executable: "/usr/bin/afconvert", arguments: args)
        } catch {
            if let ffmpeg = ExternalTools.ffmpegPath {
                try await convertMediaViaFFmpeg(ffmpeg: ffmpeg, inputURL: inputURL, targetFormat: targetFormat, outputURL: outputURL)
            } else {
                throw error
            }
        }
    }

    // MARK: - Optional FFmpeg Accelerated Encoders

    private static func convertGIFViaFFmpeg(
        ffmpeg: String,
        inputURL: URL,
        outputURL: URL,
        options: ConversionOptions
    ) async throws {
        let fps = max(4, min(24, options.gifFPS))
        let width: Int
        switch options.resizePreset {
        case .original, .max1920: width = 720
        case .max1080: width = 640
        case .half: width = 480
        }
        let filter = "fps=\(fps),scale=\(width):-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse"
        try await ProcessRunner.run(
            executable: ffmpeg,
            arguments: ["-y", "-i", inputURL.path, "-vf", filter, "-loop", "0", outputURL.path]
        )
    }

    private static func convertMediaViaFFmpeg(
        ffmpeg: String,
        inputURL: URL,
        targetFormat: FileFormat,
        outputURL: URL
    ) async throws {
        var args = ["-y", "-i", inputURL.path]
        switch targetFormat {
        case .mp4:
            args += ["-c:v", "libx264", "-preset", "fast", "-crf", "22", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart"]
        case .mov:
            args += ["-c:v", "libx264", "-preset", "fast", "-crf", "20", "-c:a", "aac"]
        case .webm:
            args += ["-c:v", "libvpx-vp9", "-crf", "32", "-b:v", "0", "-c:a", "libopus"]
        case .mkv:
            args += ["-c:v", "libx264", "-preset", "fast", "-crf", "22", "-c:a", "aac"]
        case .m4a:
            args += ["-vn", "-c:a", "aac", "-b:a", "192k"]
        case .wav:
            args += ["-vn", "-c:a", "pcm_s16le"]
        case .flac:
            args += ["-vn", "-c:a", "flac"]
        case .aiff:
            args += ["-vn", "-c:a", "pcm_s16be"]
        case .mp3:
            args += ["-vn", "-c:a", "libmp3lame", "-q:a", "2"]
        default:
            break
        }
        args.append(outputURL.path)
        try await ProcessRunner.run(executable: ffmpeg, arguments: args)
    }
}
