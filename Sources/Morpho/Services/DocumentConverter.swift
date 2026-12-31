import Foundation
import AppKit
import CoreGraphics
import PDFKit
import WebKit

enum DocumentConverter {
    // MARK: - Images -> Single or Individual PDF

    static func imagesToPDF(
        imageURLs: [URL],
        sourceFormats: [FileFormat],
        outputURL: URL,
        options: ConversionOptions
    ) async throws {
        let pdfDoc = PDFDocument()
        for (idx, url) in imageURLs.enumerated() {
            let fmt = idx < sourceFormats.count ? sourceFormats[idx] : (FileFormat.from(url: url) ?? .png)
            let cgImage = try await ImageConverter.loadCGImage(from: url, sourceFormat: fmt, resize: options.resizePreset)
            let finalCG: CGImage
            if options.backgroundFill == .white {
                finalCG = ImageConverter.flattenAlpha(of: cgImage, background: BackgroundFill.white.cgColor) ?? cgImage
            } else {
                finalCG = cgImage
            }
            let nsImage = NSImage(cgImage: finalCG, size: NSSize(width: finalCG.width, height: finalCG.height))
            if let page = PDFPage(image: nsImage) {
                pdfDoc.insert(page, at: pdfDoc.pageCount)
            }
        }

        guard pdfDoc.pageCount > 0, pdfDoc.write(to: outputURL) else {
            throw ConversionError.encodingFailed("PDF belgesi oluşturulamadı.")
        }
    }

    // MARK: - PDF -> Images (Single file for 1-page PDF, folder for multi-page PDF)

    static func pdfToImages(
        pdfURL: URL,
        targetFormat: FileFormat,
        proposedOutputURL: URL,
        options: ConversionOptions,
        onProgress: @Sendable (Double) -> Void
    ) async throws -> URL {
        guard let pdfDoc = PDFDocument(url: pdfURL), pdfDoc.pageCount > 0 else {
            throw ConversionError.unreadableSource(pdfURL.lastPathComponent)
        }

        let totalPages = pdfDoc.pageCount
        if totalPages == 1, let page = pdfDoc.page(at: 0) {
            let cg = try renderPDFPage(page, scale: 2.0)
            try await ImageConverter.encodeCGImage(
                cg,
                sourceURL: nil,
                to: targetFormat,
                outputURL: proposedOutputURL,
                options: options
            )
            onProgress(1.0)
            return proposedOutputURL
        }

        // Multi-page PDF -> dedicated folder
        let parentDir = proposedOutputURL.deletingLastPathComponent()
        let baseStem = proposedOutputURL.deletingPathExtension().lastPathComponent
        let folderURL = uniqueDirectoryURL(in: parentDir, baseName: "\(baseStem)_sayfalar")
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)

        for idx in 0..<totalPages {
            guard let page = pdfDoc.page(at: idx) else { continue }
            let cg = try renderPDFPage(page, scale: 2.0)
            let pageName = String(format: "%@_sayfa_%03d.%@", baseStem, idx + 1, targetFormat.fileExtension)
            let pageURL = folderURL.appendingPathComponent(pageName)
            try await ImageConverter.encodeCGImage(
                cg,
                sourceURL: nil,
                to: targetFormat,
                outputURL: pageURL,
                options: options
            )
            onProgress(Double(idx + 1) / Double(totalPages))
        }

        return folderURL
    }

    private static func renderPDFPage(_ page: PDFPage, scale: CGFloat) throws -> CGImage {
        let box = page.bounds(for: .mediaBox)
        let width = max(1, Int((box.width * scale).rounded()))
        let height = max(1, Int((box.height * scale).rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ConversionError.encodingFailed("PDF sayfası çizim belleği oluşturulamadı.")
        }

        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -box.origin.x, y: -box.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()

        guard let cg = ctx.makeImage() else {
            throw ConversionError.encodingFailed("PDF sayfası görüntüye aktarılamadı.")
        }
        return cg
    }

    // MARK: - Markdown / HTML / DOCX / RTF / ODT / TXT

    static func convertDocument(
        inputURL: URL,
        sourceFormat: FileFormat,
        targetFormat: FileFormat,
        outputURL: URL
    ) async throws {
        switch (sourceFormat, targetFormat) {
        case (.md, .html):
            let md = try String(contentsOf: inputURL, encoding: .utf8)
            let html = MarkdownHTMLBuilder.wrapFullDocument(
                title: inputURL.deletingPathExtension().lastPathComponent,
                bodyHTML: MarkdownHTMLBuilder.toHTML(md)
            )
            try html.write(to: outputURL, atomically: true, encoding: .utf8)

        case (.md, .pdf):
            let md = try String(contentsOf: inputURL, encoding: .utf8)
            let html = MarkdownHTMLBuilder.wrapFullDocument(
                title: inputURL.deletingPathExtension().lastPathComponent,
                bodyHTML: MarkdownHTMLBuilder.toHTML(md)
            )
            let pdfData = try await HTMLPDFRenderer.render(html: html, baseURL: inputURL.deletingLastPathComponent())
            try pdfData.write(to: outputURL, options: .atomic)

        case (.md, .docx), (.md, .rtf), (.md, .odt), (.md, .txt):
            let md = try String(contentsOf: inputURL, encoding: .utf8)
            let html = MarkdownHTMLBuilder.wrapFullDocument(
                title: inputURL.deletingPathExtension().lastPathComponent,
                bodyHTML: MarkdownHTMLBuilder.toHTML(md)
            )
            let tempHTML = FileManager.default.temporaryDirectory
                .appendingPathComponent("morpho_\(UUID().uuidString).html")
            defer { try? FileManager.default.removeItem(at: tempHTML) }
            try html.write(to: tempHTML, atomically: true, encoding: .utf8)
            try await runTextUtil(inputURL: tempHTML, targetFormat: targetFormat, outputURL: outputURL)

        case (.html, .pdf):
            let html = try String(contentsOf: inputURL, encoding: .utf8)
            let pdfData = try await HTMLPDFRenderer.render(html: html, baseURL: inputURL.deletingLastPathComponent())
            try pdfData.write(to: outputURL, options: .atomic)

        case (.txt, .pdf):
            let raw = try String(contentsOf: inputURL, encoding: .utf8)
            let escaped = MarkdownHTMLBuilder.escapeHTML(raw)
            let html = MarkdownHTMLBuilder.wrapFullDocument(
                title: inputURL.deletingPathExtension().lastPathComponent,
                bodyHTML: "<pre style=\"white-space: pre-wrap; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px;\">\(escaped)</pre>"
            )
            let pdfData = try await HTMLPDFRenderer.render(html: html, baseURL: nil)
            try pdfData.write(to: outputURL, options: .atomic)

        case (.docx, .pdf), (.rtf, .pdf), (.odt, .pdf):
            let tempHTML = FileManager.default.temporaryDirectory
                .appendingPathComponent("morpho_\(UUID().uuidString).html")
            defer { try? FileManager.default.removeItem(at: tempHTML) }
            try await runTextUtil(inputURL: inputURL, targetFormat: .html, outputURL: tempHTML)
            let html = try String(contentsOf: tempHTML, encoding: .utf8)
            let pdfData = try await HTMLPDFRenderer.render(html: html, baseURL: tempHTML.deletingLastPathComponent())
            try pdfData.write(to: outputURL, options: .atomic)

        case (.txt, .md):
            let raw = try String(contentsOf: inputURL, encoding: .utf8)
            try raw.write(to: outputURL, atomically: true, encoding: .utf8)

        case (.html, .md):
            try await runTextUtil(inputURL: inputURL, targetFormat: .txt, outputURL: outputURL)

        default:
            try await runTextUtil(inputURL: inputURL, targetFormat: targetFormat, outputURL: outputURL)
        }
    }

    private static func runTextUtil(inputURL: URL, targetFormat: FileFormat, outputURL: URL) async throws {
        let fmtArg: String
        switch targetFormat {
        case .html: fmtArg = "html"
        case .rtf: fmtArg = "rtf"
        case .txt, .md: fmtArg = "txt"
        case .docx: fmtArg = "docx"
        case .odt: fmtArg = "odt"
        default:
            throw ConversionError.unsupportedConversion(from: .txt, to: targetFormat)
        }

        try await ProcessRunner.run(
            executable: "/usr/bin/textutil",
            arguments: ["-convert", fmtArg, "-output", outputURL.path, inputURL.path]
        )
    }

    private static func uniqueDirectoryURL(in directory: URL, baseName: String) -> URL {
        var candidate = directory.appendingPathComponent(baseName)
        var index = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName)_\(index)")
            index += 1
        }
        return candidate
    }
}

// MARK: - Pure-Swift Clean Markdown -> HTML Builder

enum MarkdownHTMLBuilder {
    static func wrapFullDocument(title: String, bodyHTML: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="tr">
        <head>
        <meta charset="UTF-8">
        <title>\(escapeHTML(title))</title>
        <style>
          body {
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
            line-height: 1.65;
            color: #1d1d1f;
            max-width: 760px;
            margin: 36px auto;
            padding: 0 28px;
            font-size: 14px;
          }
          h1, h2, h3, h4 { color: #111; font-weight: 650; margin-top: 1.5em; margin-bottom: 0.5em; }
          h1 { font-size: 26px; border-bottom: 1px solid #e5e5ea; padding-bottom: 8px; }
          h2 { font-size: 20px; border-bottom: 1px solid #f2f2f7; padding-bottom: 6px; }
          h3 { font-size: 16px; }
          code {
            font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
            background: #f4f4f8;
            padding: 2px 6px;
            border-radius: 5px;
            font-size: 0.9em;
          }
          pre {
            background: #f4f4f8;
            padding: 14px 16px;
            border-radius: 10px;
            overflow-x: auto;
          }
          pre code { background: none; padding: 0; }
          blockquote {
            border-left: 3px solid #007aff;
            margin: 1em 0;
            padding: 4px 16px;
            color: #555;
            background: #f9f9fc;
            border-radius: 0 8px 8px 0;
          }
          table { border-collapse: collapse; width: 100%; margin: 16px 0; font-size: 13px; }
          th, td { border: 1px solid #d1d1d6; padding: 8px 12px; text-align: left; }
          th { background: #f2f2f7; font-weight: 600; }
          hr { border: none; border-top: 1px solid #e5e5ea; margin: 24px 0; }
          a { color: #0066cc; text-decoration: none; }
        </style>
        </head>
        <body>
        \(bodyHTML)
        </body>
        </html>
        """
    }

    static func toHTML(_ markdown: String) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var out: [String] = []
        var inCodeBlock = false
        var codeBuffer: [String] = []
        var inList = false
        var tableRows: [[String]] = []

        func flushList() {
            if inList {
                out.append("</ul>")
                inList = false
            }
        }

        func flushTable() {
            guard !tableRows.isEmpty else { return }
            var html = "<table>"
            for (rIdx, row) in tableRows.enumerated() {
                if rIdx == 1 && row.allSatisfy({ $0.trimmingCharacters(in: CharacterSet(charactersIn: "-: ")).isEmpty }) {
                    continue
                }
                let tag = rIdx == 0 ? "th" : "td"
                let cells = row.map { "<\(tag)>\(formatInline($0))</\(tag)>" }.joined()
                html += "<tr>\(cells)</tr>"
            }
            html += "</table>"
            out.append(html)
            tableRows.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                flushList()
                flushTable()
                if inCodeBlock {
                    out.append("<pre><code>\(escapeHTML(codeBuffer.joined(separator: "\n")))</code></pre>")
                    codeBuffer.removeAll()
                    inCodeBlock = false
                } else {
                    inCodeBlock = true
                }
                continue
            }

            if inCodeBlock {
                codeBuffer.append(line)
                continue
            }

            // Markdown table detection
            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") && trimmed.count > 2 {
                flushList()
                let inner = String(trimmed.dropFirst().dropLast())
                let cols = inner.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                tableRows.append(cols)
                continue
            } else {
                flushTable()
            }

            if trimmed.isEmpty {
                flushList()
                continue
            }

            if trimmed == "---" || trimmed == "***" {
                flushList()
                out.append("<hr>")
            } else if trimmed.hasPrefix("#### ") {
                flushList()
                out.append("<h4>\(formatInline(String(trimmed.dropFirst(5))))</h4>")
            } else if trimmed.hasPrefix("### ") {
                flushList()
                out.append("<h3>\(formatInline(String(trimmed.dropFirst(4))))</h3>")
            } else if trimmed.hasPrefix("## ") {
                flushList()
                out.append("<h2>\(formatInline(String(trimmed.dropFirst(3))))</h2>")
            } else if trimmed.hasPrefix("# ") {
                flushList()
                out.append("<h1>\(formatInline(String(trimmed.dropFirst(2))))</h1>")
            } else if trimmed.hasPrefix("> ") {
                flushList()
                out.append("<blockquote>\(formatInline(String(trimmed.dropFirst(2))))</blockquote>")
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                if !inList {
                    out.append("<ul>")
                    inList = true
                }
                out.append("<li>\(formatInline(String(trimmed.dropFirst(2))))</li>")
            } else {
                flushList()
                out.append("<p>\(formatInline(trimmed))</p>")
            }
        }

        if inCodeBlock {
            out.append("<pre><code>\(escapeHTML(codeBuffer.joined(separator: "\n")))</code></pre>")
        }
        flushList()
        flushTable()
        return out.joined(separator: "\n")
    }

    static func formatInline(_ text: String) -> String {
        var s = escapeHTML(text)
        s = replaceRegex(in: s, pattern: "`([^`]+)`", template: "<code>$1</code>")
        s = replaceRegex(in: s, pattern: "\\*\\*([^*]+)\\*\\*", template: "<strong>$1</strong>")
        s = replaceRegex(in: s, pattern: "\\*([^*]+)\\*", template: "<em>$1</em>")
        s = replaceRegex(in: s, pattern: "\\[([^\\]]+)\\]\\(([^)]+)\\)", template: "<a href=\"$2\">$1</a>")
        return s
    }

    static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func replaceRegex(in input: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: template)
    }
}

// MARK: - Headless WKWebView HTML -> Vector PDF Renderer

@MainActor
final class HTMLPDFRenderer: NSObject, WKNavigationDelegate {
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var retainedWebView: WKWebView?

    static func render(html: String, baseURL: URL?) async throws -> Data {
        let renderer = HTMLPDFRenderer()
        return try await renderer.exportPDF(html: html, baseURL: baseURL)
    }

    private func exportPDF(html: String, baseURL: URL?) async throws -> Data {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 794, height: 1123))
        webView.navigationDelegate = self
        self.retainedWebView = webView
        defer { self.retainedWebView = nil }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.loadContinuation = cont
            webView.loadHTMLString(html, baseURL: baseURL)
        }

        try? await Task.sleep(nanoseconds: 120_000_000)

        let config = WKPDFConfiguration()
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            webView.createPDF(configuration: config) { result in
                cont.resume(with: result)
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.loadContinuation?.resume()
            self.loadContinuation = nil
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.loadContinuation?.resume(throwing: error)
            self.loadContinuation = nil
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.loadContinuation?.resume(throwing: error)
            self.loadContinuation = nil
        }
    }
}
