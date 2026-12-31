import Foundation
import UniformTypeIdentifiers
import SwiftUI

enum FormatCategory: String, CaseIterable, Identifiable {
    case image = "Görsel"
    case document = "PDF & Belge"
    case video = "Video"
    case audio = "Ses"
    case data = "Veri"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .image: return "photo.on.rectangle.angled"
        case .document: return "doc.richtext"
        case .video: return "film"
        case .audio: return "waveform"
        case .data: return "curlybraces.square"
        }
    }

    var accentColor: Color {
        switch self {
        case .image: return .blue
        case .document: return .orange
        case .video: return .purple
        case .audio: return .pink
        case .data: return .teal
        }
    }
}

enum FileFormat: String, CaseIterable, Identifiable, Hashable {
    // Görsel
    case png = "PNG"
    case jpg = "JPG"
    case webp = "WEBP"
    case heic = "HEIC"
    case avif = "AVIF"
    case svg = "SVG"
    case gif = "GIF"
    case ico = "ICO"
    case tiff = "TIFF"
    case bmp = "BMP"

    // PDF & Belge
    case pdf = "PDF"
    case md = "MD"
    case html = "HTML"
    case docx = "DOCX"
    case rtf = "RTF"
    case odt = "ODT"
    case txt = "TXT"

    // Video
    case mp4 = "MP4"
    case mov = "MOV"
    case webm = "WEBM"
    case mkv = "MKV"

    // Ses
    case m4a = "M4A"
    case mp3 = "MP3"
    case wav = "WAV"
    case flac = "FLAC"
    case aiff = "AIFF"

    // Veri
    case json = "JSON"
    case csv = "CSV"
    case yaml = "YAML"
    case xml = "XML"
    case plist = "PLIST"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpg: return "jpg"
        case .webp: return "webp"
        case .heic: return "heic"
        case .avif: return "avif"
        case .svg: return "svg"
        case .gif: return "gif"
        case .ico: return "ico"
        case .tiff: return "tiff"
        case .bmp: return "bmp"
        case .pdf: return "pdf"
        case .md: return "md"
        case .html: return "html"
        case .docx: return "docx"
        case .rtf: return "rtf"
        case .odt: return "odt"
        case .txt: return "txt"
        case .mp4: return "mp4"
        case .mov: return "mov"
        case .webm: return "webm"
        case .mkv: return "mkv"
        case .m4a: return "m4a"
        case .mp3: return "mp3"
        case .wav: return "wav"
        case .flac: return "flac"
        case .aiff: return "aiff"
        case .json: return "json"
        case .csv: return "csv"
        case .yaml: return "yaml"
        case .xml: return "xml"
        case .plist: return "plist"
        }
    }

    var category: FormatCategory {
        switch self {
        case .png, .jpg, .webp, .heic, .avif, .svg, .gif, .ico, .tiff, .bmp:
            return .image
        case .pdf, .md, .html, .docx, .rtf, .odt, .txt:
            return .document
        case .mp4, .mov, .webm, .mkv:
            return .video
        case .m4a, .mp3, .wav, .flac, .aiff:
            return .audio
        case .json, .csv, .yaml, .xml, .plist:
            return .data
        }
    }

    var requiresFFmpegForEncoding: Bool {
        switch self {
        case .mp3, .webm, .mkv:
            return true
        default:
            return false
        }
    }

    var supportsLossyQuality: Bool {
        switch self {
        case .jpg, .webp, .heic, .avif:
            return true
        default:
            return false
        }
    }

    var isOpaqueRaster: Bool {
        switch self {
        case .jpg, .bmp:
            return true
        default:
            return false
        }
    }

    static func from(url: URL) -> FileFormat? {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "png": return .png
        case "jpg", "jpeg", "jfif": return .jpg
        case "webp": return .webp
        case "heic", "heif": return .heic
        case "avif": return .avif
        case "svg": return .svg
        case "gif": return .gif
        case "ico": return .ico
        case "tif", "tiff": return .tiff
        case "bmp": return .bmp
        case "pdf": return .pdf
        case "md", "markdown": return .md
        case "htm", "html": return .html
        case "doc", "docx": return .docx
        case "rtf": return .rtf
        case "odt": return .odt
        case "txt", "text": return .txt
        case "mp4", "m4v": return .mp4
        case "mov", "qt": return .mov
        case "webm": return .webm
        case "mkv": return .mkv
        case "m4a", "aac": return .m4a
        case "mp3": return .mp3
        case "wav", "wave": return .wav
        case "flac": return .flac
        case "aif", "aiff": return .aiff
        case "json": return .json
        case "csv", "tsv": return .csv
        case "yml", "yaml": return .yaml
        case "xml": return .xml
        case "plist": return .plist
        default: return nil
        }
    }

    func compatibleTargets(ffmpegAvailable: Bool) -> [FileFormat] {
        var targets: [FileFormat]
        switch self {
        case .png, .jpg, .webp, .heic, .avif, .svg, .gif, .ico, .tiff, .bmp:
            targets = [.jpg, .png, .webp, .heic, .avif, .pdf, .ico, .tiff, .bmp, .gif]
        case .pdf:
            targets = [.png, .jpg, .webp, .heic, .tiff]
        case .md:
            targets = [.pdf, .html, .rtf, .docx, .txt]
        case .html:
            targets = [.pdf, .docx, .rtf, .odt, .txt, .md]
        case .docx, .rtf, .odt:
            targets = [.pdf, .docx, .rtf, .html, .odt, .txt]
        case .txt:
            targets = [.pdf, .html, .rtf, .docx, .md]
        case .mp4, .mov, .webm, .mkv:
            targets = [.mp4, .gif, .mov, .m4a, .wav, .flac, .aiff, .mp3, .webm, .mkv]
        case .m4a, .mp3, .wav, .flac, .aiff:
            targets = [.m4a, .wav, .flac, .aiff, .mp3]
        case .json:
            targets = [.csv, .yaml, .xml, .plist, .md, .html]
        case .csv:
            targets = [.json, .yaml, .xml, .md, .html]
        case .yaml:
            targets = [.json, .csv, .xml, .plist]
        case .xml:
            targets = [.json, .yaml, .plist]
        case .plist:
            targets = [.json, .yaml, .xml]
        }

        targets.removeAll { $0 == self }
        if !ffmpegAvailable {
            targets.removeAll { $0.requiresFFmpegForEncoding }
        }
        return targets
    }

    func defaultTarget(ffmpegAvailable: Bool) -> FileFormat {
        switch self {
        case .png, .heic, .webp, .avif, .tiff, .bmp, .svg:
            return .jpg
        case .jpg, .ico:
            return .png
        case .gif:
            return ffmpegAvailable ? .mp4 : .png
        case .pdf:
            return .png
        case .md, .html, .docx, .rtf, .odt, .txt:
            return .pdf
        case .mov, .webm, .mkv:
            return .mp4
        case .mp4:
            return .gif
        case .mp3, .wav, .flac, .aiff:
            return .m4a
        case .m4a:
            return ffmpegAvailable ? .mp3 : .wav
        case .json:
            return .csv
        case .csv, .yaml, .xml, .plist:
            return .json
        }
    }

    static var allSupportedExtensions: [String] {
        [
            "png", "jpg", "jpeg", "webp", "heic", "heif", "avif", "svg", "gif", "ico", "tif", "tiff", "bmp",
            "pdf", "md", "markdown", "html", "htm", "doc", "docx", "rtf", "odt", "txt",
            "mp4", "m4v", "mov", "webm", "mkv",
            "m4a", "aac", "mp3", "wav", "flac", "aif", "aiff",
            "json", "csv", "yml", "yaml", "xml", "plist"
        ]
    }
}
