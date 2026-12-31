import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import WebKit

enum ImageConverter {
    static var supportedDestinations: Set<String> {
        let arr = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        return Set(arr)
    }

    static func convert(
        inputURL: URL,
        sourceFormat: FileFormat,
        targetFormat: FileFormat,
        outputURL: URL,
        options: ConversionOptions
    ) async throws {
        let cgImage = try await loadCGImage(from: inputURL, sourceFormat: sourceFormat, resize: options.resizePreset)
        try await encodeCGImage(
            cgImage,
            sourceURL: inputURL,
            to: targetFormat,
            outputURL: outputURL,
            options: options
        )
    }

    static func loadCGImage(
        from url: URL,
        sourceFormat: FileFormat,
        resize: ResizePreset
    ) async throws -> CGImage {
        if sourceFormat == .svg {
            return try await rasterizeSVG(url: url, resize: resize)
        }

        let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let source = CGImageSourceCreateWithURL(url as CFURL, srcOpts as CFDictionary),
           CGImageSourceGetCount(source) > 0 {
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let rawW = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
            let rawH = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0

            if rawW > 0 && rawH > 0 {
                let maxDim = resize.targetMaxDimension(width: rawW, height: rawH)
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(16, maxDim)
                ]
                if let transformed = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
                    return transformed
                }
            }

            if let direct = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                return resizeCGImageIfNeeded(direct, preset: resize)
            }
        }

        // Fallback via NSImage (handles edge-case ICO/SVG/WebP representations)
        if let nsImg = NSImage(contentsOf: url), nsImg.isValid {
            var rect = NSRect(origin: .zero, size: nsImg.size)
            if let cg = nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                return resizeCGImageIfNeeded(cg, preset: resize)
            }
        }

        throw ConversionError.unreadableSource(url.lastPathComponent)
    }

    static func encodeCGImage(
        _ inputImage: CGImage,
        sourceURL: URL?,
        to targetFormat: FileFormat,
        outputURL: URL,
        options: ConversionOptions
    ) async throws {
        let preparedImage: CGImage
        if targetFormat.isOpaqueRaster {
            preparedImage = flattenAlpha(of: inputImage, background: options.backgroundFill.cgColor) ?? inputImage
        } else {
            preparedImage = inputImage
        }

        switch targetFormat {
        case .ico:
            let icoData = try encodeMultiSizeICO(from: preparedImage)
            try icoData.write(to: outputURL, options: .atomic)
            return

        case .webp:
            try await encodeWebP(image: preparedImage, outputURL: outputURL, quality: options.quality)
            return

        case .avif:
            try await encodeAVIF(image: preparedImage, outputURL: outputURL, quality: options.quality)
            return

        default:
            break
        }

        let uti: CFString
        switch targetFormat {
        case .png: uti = UTType.png.identifier as CFString
        case .jpg: uti = UTType.jpeg.identifier as CFString
        case .heic: uti = UTType.heic.identifier as CFString
        case .tiff: uti = UTType.tiff.identifier as CFString
        case .bmp: uti = UTType.bmp.identifier as CFString
        case .gif: uti = UTType.gif.identifier as CFString
        default:
            throw ConversionError.unsupportedConversion(from: .png, to: targetFormat)
        }

        guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, uti, 1, nil) else {
            throw ConversionError.encodingFailed("\(targetFormat.rawValue) kodlayıcısı oluşturulamadı.")
        }

        var props: [CFString: Any] = [:]
        if !options.stripMetadata,
           let srcURL = sourceURL,
           let src = CGImageSourceCreateWithURL(srcURL as CFURL, nil),
           var existing = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            existing[kCGImagePropertyOrientation] = 1
            props = existing
        }

        if targetFormat.supportsLossyQuality {
            props[kCGImageDestinationLossyCompressionQuality] = options.quality
        }

        CGImageDestinationAddImage(destination, preparedImage, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ConversionError.encodingFailed("\(targetFormat.rawValue) dosyası diske yazılamadı.")
        }
    }

    // MARK: - Alpha Flattening & Resizing

    static func flattenAlpha(of image: CGImage, background: CGColor) -> CGImage? {
        let width = image.width
        let height = image.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(background)
        ctx.fill(rect)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    static func resizeCGImage(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: max(1, width),
            height: max(1, height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: max(1, width), height: max(1, height)))
        return ctx.makeImage()
    }

    private static func resizeCGImageIfNeeded(_ image: CGImage, preset: ResizePreset) -> CGImage {
        guard preset != .original else { return image }
        let currentMax = max(image.width, image.height)
        let targetMax = preset.targetMaxDimension(width: image.width, height: image.height)
        guard targetMax < currentMax, currentMax > 0 else { return image }

        let scale = Double(targetMax) / Double(currentMax)
        let newW = max(1, Int((Double(image.width) * scale).rounded()))
        let newH = max(1, Int((Double(image.height) * scale).rounded()))
        return resizeCGImage(image, width: newW, height: newH) ?? image
    }

    // MARK: - Pure-Swift Multi-Resolution ICO Encoder (16, 32, 48, 256 px)

    private static func encodeMultiSizeICO(from image: CGImage) throws -> Data {
        let sizes = [16, 32, 48, 256]
        var pngPayloads: [(size: Int, data: Data)] = []

        for dim in sizes {
            guard let scaled = resizeCGImage(image, width: dim, height: dim),
                  let pngData = encodePNGData(from: scaled) else {
                continue
            }
            pngPayloads.append((dim, pngData))
        }

        guard !pngPayloads.isEmpty else {
            throw ConversionError.encodingFailed("ICO katmanları oluşturulamadı.")
        }

        var out = Data()
        // ICONDIR header (6 bytes)
        out.appendUInt16LE(0) // Reserved
        out.appendUInt16LE(1) // Type 1 = ICO
        out.appendUInt16LE(UInt16(pngPayloads.count))

        var currentOffset = UInt32(6 + pngPayloads.count * 16)
        for entry in pngPayloads {
            let dimByte: UInt8 = entry.size >= 256 ? 0 : UInt8(entry.size)
            out.append(dimByte)                     // Width
            out.append(dimByte)                     // Height
            out.append(0)                           // Palette count
            out.append(0)                           // Reserved
            out.appendUInt16LE(1)                   // Color planes
            out.appendUInt16LE(32)                  // Bits per pixel
            out.appendUInt32LE(UInt32(entry.data.count))
            out.appendUInt32LE(currentOffset)
            currentOffset += UInt32(entry.data.count)
        }

        for entry in pngPayloads {
            out.append(entry.data)
        }
        return out
    }

    static func encodePNGData(from image: CGImage) -> Data? {
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }

    // MARK: - WebP & AVIF Encoders

    private static func encodeWebP(image: CGImage, outputURL: URL, quality: Double) async throws {
        if supportedDestinations.contains("org.webmproject.webp") {
            if let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, "org.webmproject.webp" as CFString, 1, nil) {
                let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
                CGImageDestinationAddImage(dest, image, props as CFDictionary)
                if CGImageDestinationFinalize(dest) { return }
            }
        }

        if let cwebp = ExternalTools.cwebpPath {
            let tempPNG = FileManager.default.temporaryDirectory.appendingPathComponent("morpho_\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tempPNG) }
            guard let pngData = encodePNGData(from: image) else {
                throw ConversionError.encodingFailed("Geçici PNG oluşturulamadı.")
            }
            try pngData.write(to: tempPNG)
            let qInt = max(1, min(100, Int((quality * 100).rounded())))
            try await ProcessRunner.run(
                executable: cwebp,
                arguments: ["-q", "\(qInt)", tempPNG.path, "-o", outputURL.path]
            )
            return
        }

        if let ffmpeg = ExternalTools.ffmpegPath {
            let tempPNG = FileManager.default.temporaryDirectory.appendingPathComponent("morpho_\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tempPNG) }
            guard let pngData = encodePNGData(from: image) else {
                throw ConversionError.encodingFailed("Geçici PNG oluşturulamadı.")
            }
            try pngData.write(to: tempPNG)
            let qInt = max(1, min(100, Int((quality * 100).rounded())))
            try await ProcessRunner.run(
                executable: ffmpeg,
                arguments: ["-y", "-i", tempPNG.path, "-quality", "\(qInt)", outputURL.path]
            )
            return
        }

        // Native WebKit Canvas WebP fallback (zero external dependencies on modern macOS)
        guard let pngData = encodePNGData(from: image) else {
            throw ConversionError.encodingFailed("WebP için kaynak görüntü hazırlanamadı.")
        }
        let webpData = try await WebCanvasEncoder.shared.encodeToWebP(pngData: pngData, quality: quality)
        try webpData.write(to: outputURL, options: .atomic)
    }

    private static func encodeAVIF(image: CGImage, outputURL: URL, quality: Double) async throws {
        if supportedDestinations.contains("public.avif") {
            if let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.avif" as CFString, 1, nil) {
                let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
                CGImageDestinationAddImage(dest, image, props as CFDictionary)
                if CGImageDestinationFinalize(dest) { return }
            }
        }

        if let avifenc = ExternalTools.avifencPath {
            let tempPNG = FileManager.default.temporaryDirectory.appendingPathComponent("morpho_\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tempPNG) }
            guard let pngData = encodePNGData(from: image) else {
                throw ConversionError.encodingFailed("Geçici PNG oluşturulamadı.")
            }
            try pngData.write(to: tempPNG)
            let qInt = max(1, min(100, Int((quality * 100).rounded())))
            try await ProcessRunner.run(
                executable: avifenc,
                arguments: ["-q", "\(qInt)", tempPNG.path, outputURL.path]
            )
            return
        }

        if let ffmpeg = ExternalTools.ffmpegPath {
            let tempPNG = FileManager.default.temporaryDirectory.appendingPathComponent("morpho_\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tempPNG) }
            guard let pngData = encodePNGData(from: image) else {
                throw ConversionError.encodingFailed("Geçici PNG oluşturulamadı.")
            }
            try pngData.write(to: tempPNG)
            try await ProcessRunner.run(
                executable: ffmpeg,
                arguments: ["-y", "-i", tempPNG.path, outputURL.path]
            )
            return
        }

        throw ConversionError.missingExternalTool(
            tool: "AVIF Kodlayıcı",
            hint: "AVIF çıktısı için macOS 14 Sonoma+ veya 'brew install libavif' gereklidir."
        )
    }

    // MARK: - SVG Rasterizer

    private static func rasterizeSVG(url: URL, resize: ResizePreset) async throws -> CGImage {
        if let nsImg = NSImage(contentsOf: url), nsImg.isValid, nsImg.size.width > 1, nsImg.size.height > 1 {
            let baseW = Int(max(512, nsImg.size.width * 2))
            let baseH = Int((Double(baseW) * (Double(nsImg.size.height) / Double(nsImg.size.width))).rounded())
            let maxDim = resize == .original ? max(baseW, baseH) : resize.targetMaxDimension(width: baseW, height: baseH)
            let scale = Double(maxDim) / Double(max(baseW, baseH))
            let outW = max(16, Int((Double(baseW) * scale).rounded()))
            let outH = max(16, Int((Double(baseH) * scale).rounded()))

            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                let graphicsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = graphicsCtx
                nsImg.draw(in: NSRect(x: 0, y: 0, width: outW, height: outH))
                NSGraphicsContext.restoreGraphicsState()
                if let cg = ctx.makeImage() {
                    return cg
                }
            }
        }

        // Fallback to WebKit SVG renderer for complex CSS/gradient SVGs
        let svgString = try String(contentsOf: url, encoding: .utf8)
        let pngData = try await WebCanvasEncoder.shared.rasterizeSVGToPNG(svgMarkup: svgString)
        guard let src = CGImageSourceCreateWithData(pngData as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw ConversionError.unreadableSource(url.lastPathComponent)
        }
        return resizeCGImageIfNeeded(cg, preset: resize)
    }
}

// MARK: - Headless WebKit Canvas Encoder (WebP & Complex SVG)

@MainActor
final class WebCanvasEncoder: NSObject, WKNavigationDelegate {
    static let shared = WebCanvasEncoder()
    private var isReady = false
    private var readyContinuation: CheckedContinuation<Void, Never>?

    private lazy var webView: WKWebView = {
        let config = WKWebViewConfiguration()
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 64, height: 64), configuration: config)
        wv.navigationDelegate = self
        return wv
    }()

    private func ensureReady() async {
        guard !isReady else { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            self.readyContinuation = cont
            self.webView.loadHTMLString("<!DOCTYPE html><html><body></body></html>", baseURL: nil)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.isReady = true
            self.readyContinuation?.resume()
            self.readyContinuation = nil
        }
    }

    func encodeToWebP(pngData: Data, quality: Double) async throws -> Data {
        await ensureReady()
        let base64 = pngData.base64EncodedString()
        let script = """
        const img = new Image();
        await new Promise((resolve, reject) => {
            img.onload = resolve;
            img.onerror = () => reject(new Error('Görsel yüklenemedi'));
            img.src = 'data:image/png;base64,' + b64;
        });
        const canvas = document.createElement('canvas');
        canvas.width = img.naturalWidth;
        canvas.height = img.naturalHeight;
        const ctx = canvas.getContext('2d');
        ctx.drawImage(img, 0, 0);
        const url = canvas.toDataURL('image/webp', q);
        if (!url.startsWith('data:image/webp;base64,')) {
            throw new Error('WEBP_UNSUPPORTED');
        }
        return url.slice('data:image/webp;base64,'.length);
        """

        let result: Any?
        do {
            result = try await webView.callAsyncJavaScript(
                script,
                arguments: ["b64": base64, "q": quality],
                in: nil,
                contentWorld: .page
            )
        } catch {
            throw ConversionError.missingExternalTool(
                tool: "WebP Kodlayıcı",
                hint: "WebP çıktısı için Terminal'de 'brew install webp' komutunu çalıştırabilirsiniz."
            )
        }

        guard let outBase64 = result as? String,
              let decoded = Data(base64Encoded: outBase64) else {
            throw ConversionError.encodingFailed("WebP verisi çözümlenemedi.")
        }
        return decoded
    }

    func rasterizeSVGToPNG(svgMarkup: String) async throws -> Data {
        await ensureReady()
        let svgB64 = Data(svgMarkup.utf8).base64EncodedString()
        let script = """
        const img = new Image();
        await new Promise((resolve, reject) => {
            img.onload = resolve;
            img.onerror = () => reject(new Error('SVG çözümlenemedi'));
            img.src = 'data:image/svg+xml;base64,' + svgB64;
        });
        const w = Math.max(512, img.naturalWidth || 1024);
        const ratio = (img.naturalHeight && img.naturalWidth) ? (img.naturalHeight / img.naturalWidth) : 1;
        const h = Math.max(16, Math.round(w * ratio));
        const canvas = document.createElement('canvas');
        canvas.width = w;
        canvas.height = h;
        const ctx = canvas.getContext('2d');
        ctx.drawImage(img, 0, 0, w, h);
        const url = canvas.toDataURL('image/png');
        return url.slice('data:image/png;base64,'.length);
        """

        let result = try await webView.callAsyncJavaScript(
            script,
            arguments: ["svgB64": svgB64],
            in: nil,
            contentWorld: .page
        )
        guard let outBase64 = result as? String,
              let decoded = Data(base64Encoded: outBase64) else {
            throw ConversionError.encodingFailed("SVG görüntüye dönüştürülemedi.")
        }
        return decoded
    }
}

private extension Data {
    mutating func appendUInt16LE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
